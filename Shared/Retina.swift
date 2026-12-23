import Foundation

struct RetinaMode:Codable,Identifiable,Equatable {
    var id:Int
    var width:Int
    var height:Int
    var rate:Double
    var resolution:String { "\(width) × \(height)" }
    var rateName:String {
        if abs(rate-120)<0.01 {return "ProMotion · 120 Hz"}
        return rate == rate.rounded() ? "\(Int(rate)) Hz" : String(format:"%.2f Hz",rate)
    }
}

struct RetinaSettings:Codable {
    let modes:[RetinaMode]
    let current:Int
    let automatic:Bool?
    let trueTone:Bool?
    let night:Bool?
    let warmth:Int?
    let preview:Bool
    var mode:RetinaMode? { modes.first{$0.id == current} }
}
