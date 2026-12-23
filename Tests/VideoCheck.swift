import Foundation
import CoreVideo
import CoreMedia
@main class VideoCheck {
    static let frames = Frames()
    static var t:DispatchSourceTimer!
    static func main() {
        var start = Date()
        var n:Int64 = 0
        var total = 0
        frames.failure = { print("encoder error"); exit(1) }
        frames.output = { packet in
            guard let bytes = packet.image else {exit(2)}
            if packet.sequence == 1 { precondition(packet.sets?.count == 2) }
            frames.acknowledge(packet.sequence)
            total += bytes.count
            if packet.sequence == 60 {start=Date()}
            if packet.sequence == 300 {
                print("encoded",packet.sequence-60,"frames in",Date().timeIntervalSince(start),"s",total,"bytes")
                exit(0)
            }
        }
        t = DispatchSource.makeTimerSource(queue:frames.queue)
        t.schedule(deadline:.now(),repeating:1.0/60,leeway:.milliseconds(1))
        t.setEventHandler {
            var buffer:CVPixelBuffer?
            guard CVPixelBufferCreate(nil,1344,872,kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange,
                [kCVPixelBufferIOSurfacePropertiesKey:[:] as [String:String]] as CFDictionary,&buffer)==0,let buffer else {exit(3)}
            CVPixelBufferLockBaseAddress(buffer,[])
            for i in 0...1 {
                memset(CVPixelBufferGetBaseAddressOfPlane(buffer,i),Int32(i==0 ? 20+n%200:128),CVPixelBufferGetBytesPerRowOfPlane(buffer,i)*CVPixelBufferGetHeightOfPlane(buffer,i))
            }
            CVPixelBufferUnlockBaseAddress(buffer,[])
            frames.submit(buffer,at:CMTime(value:n,timescale:60))
            n += 1
        }
        t.resume()
        DispatchQueue.main.asyncAfter(deadline:.now()+8){exit(4)}
        dispatchMain()
    }
}
