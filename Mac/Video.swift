import VideoToolbox
import Foundation
import ScreenCaptureKit

final class Frames:NSObject,SCStreamOutput,SCStreamDelegate {
    let queue = DispatchQueue(label:"Dimmer.video",qos:.userInteractive)
    var failure:(()->Void)?
    var output:((DesktopPacket)->Void)?
    private var encoder:VTCompressionSession?
    private let lock = NSLock()
    private var count:UInt64 = 0
    private var ack:UInt64 = 0
    private var queued = 0
    private var newest:CVPixelBuffer?
    private var timestamp = CMTime.invalid
    private var lastInput = CMTime.invalid
    private var idle: DispatchSourceTimer?
    private var recent: CVPixelBuffer?
    private var lastUpdate = Date.distantPast
    func keepAlive() {
        // Media Source needs enough samples to start, including a static desktop.
        let t = DispatchSource.makeTimerSource(queue:queue)
        idle = t
        t.schedule(deadline:.now()+0.1,repeating:0.1)
        t.setEventHandler { [weak self] in
            guard let self, let pixels = self.recent, Date().timeIntervalSince(self.lastUpdate) > 0.085 else {return}
            self.submit(pixels,at:CMClockGetTime(CMClockGetHostTimeClock()))
        }
        t.resume()
    }
    var delivered:UInt64 { lock.withLock { count } }
    func acknowledge(_ n:UInt64) {
        lock.withLock { if n > ack && n <= count { ack = n } }
        queue.async { [weak self] in self?.drain() }
    }
    func stream(_ stream:SCStream,didStopWithError error:Error) { fail() }
    private func fail() { DispatchQueue.main.async { [weak self] in self?.failure?() } }
    func stream(_ stream:SCStream,didOutputSampleBuffer sample:CMSampleBuffer,of type:SCStreamOutputType) {
        guard type == .screen, sample.isValid,
              let meta = CMSampleBufferGetSampleAttachmentsArray(sample,createIfNecessary:false) as? [[SCStreamFrameInfo:Any]],
              let status = meta.first?[.status] as? Int, status == SCFrameStatus.complete.rawValue,
              let pixels = sample.imageBuffer else { return }
        lastUpdate = Date()
        if idle != nil {recent = pixels}
        submit(pixels,at:sample.presentationTimeStamp)
    }
    func submit(_ pixels:CVPixelBuffer,at time:CMTime) {
        newest = pixels
        timestamp = time
        drain()
    }
    private func drain() {
        guard let pixels = newest, lock.withLock({count-ack < 8 && queued < 2}) else { return }
        newest = nil
        let width = CVPixelBufferGetWidth(pixels), height = CVPixelBufferGetHeight(pixels)
        if encoder == nil {

            let options = [kVTVideoEncoderSpecification_EnableLowLatencyRateControl:true] as CFDictionary
            guard VTCompressionSessionCreate(allocator:nil,width:Int32(width),height:Int32(height),
                codecType:kCMVideoCodecType_H264,encoderSpecification:options,imageBufferAttributes:nil,
                compressedDataAllocator:nil,outputCallback:nil,refcon:nil,compressionSessionOut:&encoder) == noErr,
                let encoder else { fail(); return }
            let properties:[CFString:Any] = [
                kVTCompressionPropertyKey_RealTime:true, kVTCompressionPropertyKey_AllowFrameReordering:false,
                kVTCompressionPropertyKey_ProfileLevel:kVTProfileLevel_H264_Main_AutoLevel,
                kVTCompressionPropertyKey_ExpectedFrameRate:60,kVTCompressionPropertyKey_MaxKeyFrameInterval:60,
                kVTCompressionPropertyKey_AverageBitRate:6_000_000
            ]
            for (key,value) in properties { VTSessionSetProperty(encoder,key:key,value:value as CFTypeRef) }
            VTCompressionSessionPrepareToEncodeFrames(encoder)
        }
        guard let encoder, !lastInput.isValid || timestamp > lastInput else { return }
        lastInput = timestamp
        lock.withLock { queued += 1 }
        let status = VTCompressionSessionEncodeFrame(encoder,imageBuffer:pixels,presentationTimeStamp:timestamp,
                duration:CMTime(value:1,timescale:60),frameProperties:nil,infoFlagsOut:nil) { [weak self] err,_,sample in
            guard let self else { return }
            self.lock.withLock { self.queued -= 1 }
            if err == noErr, let sample { self.encoded(sample) }
            else if err != noErr { self.fail() }
            self.queue.async { [weak self] in self?.drain() }
        }
        if status != noErr { fail() }
    }
    private func encoded(_ sample:CMSampleBuffer) {
        guard let block = sample.dataBuffer, let desc = sample.formatDescription else { fail(); return }
        let size = CMBlockBufferGetDataLength(block)
        guard size > 0 && size < 1_400_000 else { fail(); return }
        var data = Data(count:size)
        let result = data.withUnsafeMutableBytes { raw in
            CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:size,destination:raw.baseAddress!)
        }
        guard result == noErr else { fail(); return }
        var sets = [Data]()
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample,createIfNecessary:false) as? [[CFString:Any]]
        if attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool != true {
            for i in 0...1 {
                var ptr:UnsafePointer<UInt8>?, n = 0
                guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(desc,parameterSetIndex:i,parameterSetPointerOut:&ptr,
                        parameterSetSizeOut:&n,parameterSetCountOut:nil,nalUnitHeaderLengthOut:nil) == noErr, let ptr else {fail();return}
                sets.append(Data(bytes:ptr,count:n))
            }
        }
        let serial = lock.withLock {count += 1; return count}
        let packet = DesktopPacket(image:data,sequence:serial,sets:sets.isEmpty ? nil:sets)
        DispatchQueue.main.async { [weak self] in self?.output?(packet) }
    }
    deinit { idle?.cancel(); if let encoder {VTCompressionSessionInvalidate(encoder)} }
}
