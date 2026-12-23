import AVFoundation
import UIKit

final class VideoSurface:UIView {
    override class var layerClass:AnyClass { AVSampleBufferDisplayLayer.self }
    private var renderer:AVSampleBufferVideoRenderer { (layer as! AVSampleBufferDisplayLayer).sampleBufferRenderer }
    private var format:CMVideoFormatDescription?
    private(set) var size = CGSize.zero
    func reset() { renderer.flush(removingDisplayedImage:true); format = nil; size = .zero }
    func present(_ packet:DesktopPacket) -> Bool {
        guard let bytes = packet.image, !bytes.isEmpty else { return false }
        if let sets = packet.sets, sets.count == 2, !sets[0].isEmpty, !sets[1].isEmpty {
            var desc:CMVideoFormatDescription?
            let result = sets[0].withUnsafeBytes { a in sets[1].withUnsafeBytes { b in
                CMVideoFormatDescriptionCreateFromH264ParameterSets(allocator:nil,parameterSetCount:2,
                    parameterSetPointers:[a.bindMemory(to:UInt8.self).baseAddress!,b.bindMemory(to:UInt8.self).baseAddress!],
                    parameterSetSizes:[a.count,b.count],nalUnitHeaderLength:4,formatDescriptionOut:&desc)
            }}
            guard result == noErr, let desc else {return false}
            format = desc
            let d = CMVideoFormatDescriptionGetDimensions(desc)
            size = CGSize(width:Int(d.width),height:Int(d.height))
            if renderer.status == .failed || renderer.requiresFlushToResumeDecoding {renderer.flush()}
        }
        var block:CMBlockBuffer?, sample:CMSampleBuffer?
        var length = bytes.count
        var timing = CMSampleTimingInfo(duration:CMTime(value:1,timescale:60),
            presentationTimeStamp:CMTime(value:Int64(clamping:packet.sequence),timescale:60),decodeTimeStamp:.invalid)
        guard let format, CMBlockBufferCreateWithMemoryBlock(allocator:nil,memoryBlock:nil,blockLength:length,
                blockAllocator:nil,customBlockSource:nil,offsetToData:0,dataLength:length,flags:0,blockBufferOut:&block) == 0,
              let block, bytes.withUnsafeBytes({ CMBlockBufferReplaceDataBytes(with:$0.baseAddress!,blockBuffer:block,
                    offsetIntoDestination:0,dataLength:$0.count) }) == 0,
              CMSampleBufferCreateReady(allocator:nil,dataBuffer:block,formatDescription:format,sampleCount:1,
                    sampleTimingEntryCount:1,sampleTimingArray:&timing,sampleSizeEntryCount:1,sampleSizeArray:&length,
                    sampleBufferOut:&sample) == 0, let sample else {return false}
        if let list = CMSampleBufferGetSampleAttachmentsArray(sample,createIfNecessary:true) {
            let dict = unsafeBitCast(CFArrayGetValueAtIndex(list,0),to:CFMutableDictionary.self)
            CFDictionarySetValue(dict,Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                                  Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        renderer.enqueue(sample)
        return true
    }
}
