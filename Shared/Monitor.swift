import Foundation

// The EW270Q's capability reply is narrower than the complete MCCS catalog.
// Limit the host to this model, these codes and these values.
struct MonitorItem: Identifiable {
    let id: Int
    let title: String
    var bounds: ClosedRange<Int>?
    var options: [Int:String] = [:]
    var hint: String = ""
    func accepts(_ v:Int) -> Bool { bounds?.contains(v) ?? (options[v] != nil) }
    func name(_ v:Int) -> String { options[v] ?? (bounds != nil ? String(v) : String(format:"Preset %02X",v)) }
    static func presets(_ codes:[Int]) -> [Int:String] {
        Dictionary(uniqueKeysWithValues:codes.map{($0,String(format:"Preset %02X",$0))})
    }
}
struct MonitorPage:Identifiable {
    let id:Int
    let title:String
    let icon:String
    let items:[MonitorItem]
    static let all:[MonitorPage] = [
        .init(id:0,title:"Picture",icon:"sun.max",items:[
            .init(id:0xdc,title:"Color mode",options:[0:"Standard",10:"sRGB",12:"Preset 0C",18:"User",28:"Preset 1C",29:"Preset 1D",35:"HDR",40:"Game",65:"Preset 41",66:"Preset 42",67:"Preset 43"],hint:"HDR needs HDR content. Some modes lock other picture controls."),
            .init(id:0x10,title:"Brightness",bounds:0...100),
            .init(id:0x12,title:"Contrast",bounds:0...100),
            .init(id:0x87,title:"Sharpness",bounds:1...10),
            .init(id:0x8a,title:"Saturation",bounds:0...100)
        ]),
        .init(id:1,title:"Color",icon:"paintpalette",items:[
            .init(id:0x14,title:"Color temperature",options:[4:"Warm",5:"Normal",8:"Cool",11:"User defined"]),
            .init(id:0x72,title:"Gamma",options:[80:"1.8",100:"2.0",120:"2.2",140:"2.4",160:"2.6"]),
            .init(id:0x16,title:"Red gain",bounds:0...100,hint:"Choose User defined to adjust RGB gains."),
            .init(id:0x18,title:"Green gain",bounds:0...100),
            .init(id:0x1a,title:"Blue gain",bounds:0...100)
        ]),
        .init(id:2,title:"Audio",icon:"speaker.wave.2",items:[
            .init(id:0x62,title:"Monitor volume",bounds:0...50),
            .init(id:0x8d,title:"Mute",options:[1:"Muted",2:"Sound on"]),
            .init(id:0x94,title:"Audio mode",options:MonitorItem.presets(Array(2...7)),hint:"Use the preset number reported by your BenQ. You can label it after checking the sound mode on the monitor.")
        ]),
        .init(id:3,title:"Input",icon:"cable.connector",items:[
            .init(id:0x60,title:"Video source",options:[15:"DisplayPort",17:"HDMI",19:"USB-C"],hint:"Switching can disconnect the Mac. Use the monitor joystick to switch back if the cable stops carrying controls."),
            .init(id:0x86,title:"Scaling",options:[1:"1:1",2:"Aspect",5:"Full screen"])
        ]),
        .init(id:4,title:"Learn",icon:"slider.horizontal.3",items:[
            .init(id:0x61,title:"61",options:MonitorItem.presets([1,2,3])),
            .init(id:0x6a,title:"6A",options:MonitorItem.presets([0,1])),
            .init(id:0x6d,title:"6D",options:MonitorItem.presets([0,32,64,96,128,160,192,224])),
            .init(id:0x81,title:"81",options:MonitorItem.presets([0,1,2])),
            .init(id:0xe3,title:"E3",options:MonitorItem.presets([0,1])),
            .init(id:0xee,title:"EE",options:MonitorItem.presets([0,1,2])),
            .init(id:0xf0,title:"F0",options:MonitorItem.presets([0,1,2])),
            .init(id:0xf8,title:"F8",options:MonitorItem.presets([0,10,20,30])),
            .init(id:0xfd,title:"FD",options:MonitorItem.presets([0,3,4]))
        ]),
        .init(id:5,title:"System",icon:"gearshape",items:[
            .init(id:0xcc,title:"Menu language",options:[1:"Traditional Chinese",2:"English",3:"French",4:"German",5:"Italian",6:"Japanese",7:"Korean",9:"Russian",10:"Spanish",11:"Swedish",13:"Simplified Chinese",14:"Portuguese",15:"Arabic",16:"Bulgarian",18:"Czech",20:"Dutch",23:"Greek",26:"Hungarian",30:"Polish",31:"Romanian",32:"Serbian",36:"Ukrainian"],hint:"Changes the BenQ menu language only."),
            .init(id:0xc9,title:"Firmware"),
            .init(id:0xdf,title:"MCCS version")
        ])
    ]
}

struct MonitorReply:Codable {
    let display:UInt32
    let group:Int
    var values:[Int:Int]
    var maxima:[Int:Int]
    var issued:UUID?
}
