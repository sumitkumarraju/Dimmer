import Foundation
@main struct Export {
    static func main() throws {
        let pages = MonitorPage.all.map { p -> [String:Any] in
            ["id":p.id,"title":p.title,"items":p.items.map { item -> [String:Any] in
                var entry:[String:Any] = ["id":item.id,"name":item.title,"hint":item.hint,"options":Dictionary(uniqueKeysWithValues:item.options.map { (String($0.key), $0.value) })]
                if let range=item.bounds {entry["min"]=range.lowerBound;entry["max"]=range.upperBound}
                return entry
            }]
        }
        FileHandle.standardOutput.write(try JSONSerialization.data(withJSONObject:pages,options:.sortedKeys))
    }
}
