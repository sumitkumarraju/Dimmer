import SwiftUI

struct MacBookView:View {
    @ObservedObject var link:Remote
    let screen:UInt32
    @Environment(\.dismiss) private var dismiss
    @State private var draft:Double?
    @State private var colorDraft:Double?
    @State private var previewWidth:Int?
    @State private var previewRate:Double?
    private var panel:Panel? { link.report?.panels.first{$0.id == screen && $0.active && $0.builtIn} }
    private func change(_ code:Int,_ value:Int) {
        link.perform(.init(action:.retina,id:screen,level:value,code:code))
    }
    var body:some View {
        NavigationStack {
            List {
                if let p=panel, let s=p.retina {
                    Section("Screen") {
                        let brightness = p.brightness ?? 0
                        HStack {
                            Image(systemName:"sun.min")
                            Slider(value:Binding(get:{draft ?? Double(brightness)},set:{draft=$0}),in:0...100,step:1) { editing in
                                if !editing,let v=draft {
                                    link.perform(.init(action:.brightness,id:screen,level:Int(v)))
                                    draft=nil
                                }
                            }.accessibilityLabel("MacBook brightness")
                            Text("\(Int(draft ?? Double(brightness)))%").monospacedDigit()
                        }
                        Button {change(5,brightness==0 ? 0:1)} label:{
                            Label(brightness==0 ? "Restore brightness":"Black out MacBook",systemImage:brightness==0 ? "sun.max":"moon")
                        }
                    }.listRowBackground(tile)
                    Section {
                        if let value=s.automatic { option("Automatic brightness",1,value) }
                        if let value=s.trueTone { option("True Tone",2,value) }
                        if let value=s.night { option("Night Shift",3,value) }
                        if let warmth=s.warmth {
                            VStack(alignment:.leading,spacing:8) {
                                Text("Night Shift warmth").font(.subheadline)
                                HStack {
                                    Image(systemName:"snowflake").foregroundStyle(.cyan)
                                    Slider(value:Binding(get:{colorDraft ?? Double(warmth)},set:{colorDraft=$0}),in:0...100,step:1) { editing in
                                        if !editing,let v=colorDraft {change(4,Int(v));colorDraft=nil}
                                    }.accessibilityLabel("Night Shift warmth")
                                    Image(systemName:"sun.max.fill").foregroundStyle(amber)
                                }
                            }.disabled(s.night != true)
                        }
                    } header:{Text("Color & light")} footer:{
                        Text("Night Shift follows the Mac’s schedule. Color changes can affect other compatible displays.")
                    }.listRowBackground(tile)
                    if let current=s.mode ?? s.modes.first {
                        Section {
                            if s.preview {
                                Text("Keep this display mode?").font(.headline)
                                Text("\(current.resolution)  ·  \(current.rateName)").font(.subheadline)
                                HStack {
                                    Button("Revert") {change(7,0)}.buttonStyle(.bordered)
                                    Spacer()
                                    Button("Keep") {change(7,1)}.buttonStyle(.borderedProminent)
                                }
                            } else {
                                let width=previewWidth ?? current.width
                                let list=s.modes.filter{$0.width==width}
                                let choice=list.first(where:{$0.rate == (previewRate ?? current.rate)}) ?? list.first ?? current
                                Picker("Resolution",selection:Binding(get:{width},set:{previewWidth=$0})) {
                                    ForEach(s.modes.filter{$0.rate==current.rate}) { mode in
                                        Text(mode.resolution).tag(mode.width)
                                    }
                                }
                                Picker("Refresh rate",selection:Binding(get:{choice.id},set:{ id in previewRate=list.first{$0.id==id}?.rate })) {
                                    ForEach(list){ mode in Text(mode.rateName).tag(mode.id) }
                                }
                                Button("Preview display mode") {
                                    change(6,choice.id)
                                    previewWidth=nil
                                    previewRate=nil
                                }.disabled(choice.id==s.current)
                            }
                        } header:{Text("Retina display")} footer:{
                            Text("The original mode returns after 20 seconds unless you choose Keep.")
                        }.listRowBackground(tile)
                    }
                    Section {
                        Text("Blackout lowers only the MacBook’s brightness to zero. Use Restore brightness, Wake, or your Mac’s brightness-up key to bring it back.").font(.footnote).foregroundStyle(.secondary)
                    }.listRowBackground(Color.clear)
                } else {
                    Text("Open the MacBook lid and check that Dimmer Mac 1.2 or later is running.")
                }
            }.scrollContentBackground(.hidden).background(night).navigationTitle("MacBook display")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {Button("Done"){dismiss()}}
        }.tint(amber)
            .alert("MacBook display",isPresented:Binding(get:{link.error != nil},set:{if !$0{link.error=nil}})) {
                Button("OK"){link.error=nil}
            } message: {Text(link.error ?? "")}
    }
    private func option(_ title:String,_ code:Int,_ enabled:Bool) -> some View {
        Toggle(title,isOn:Binding(get:{enabled},set:{change(code,$0 ? 1:0)}))
    }
}
