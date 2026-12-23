import SwiftUI
import VisionKit
import AVFoundation

struct Scanner: UIViewControllerRepresentable {
    let found: (String?) -> Void
    final class Delegate: NSObject, DataScannerViewControllerDelegate {
        let callback:(String?) -> Void
        var done = false
        init(_ callback: @escaping (String?) -> Void) { self.callback = callback }
        func dataScanner(_ dataScanner:DataScannerViewController,didAdd addedItems:[RecognizedItem],allItems:[RecognizedItem]) {
            for item in addedItems where !done {
                if case let .barcode(code) = item, let s = code.payloadStringValue, s.hasPrefix("dimmer1:") {
                    done = true
                    dataScanner.stopScanning()
                    callback(s)
                }
            }
        }
    }
    func makeCoordinator() -> Delegate { Delegate(found) }
    func makeUIViewController(context:Context) -> DataScannerViewController {
        let view = DataScannerViewController(recognizedDataTypes:[.barcode(symbologies:[.qr])],qualityLevel:.balanced,
                                             recognizesMultipleItems:false,isHighlightingEnabled:true)
        view.delegate = context.coordinator
        DispatchQueue.main.async { do { try view.startScanning() } catch { found(nil) } }
        return view
    }
    func updateUIViewController(_ uiViewController:DataScannerViewController,context:Context) {}
    static func dismantleUIViewController(_ uiViewController:DataScannerViewController,coordinator:Delegate) {
        uiViewController.stopScanning()
    }
}

struct PairView: View {
    @ObservedObject var link:Remote
    @State private var scan = false
    @State private var manual = false
    @State private var code = ""
    @FocusState private var entering:Bool
    var body:some View {
        VStack(alignment:.leading,spacing:22) {
            ZStack {
                Circle().fill(amber.opacity(0.08)).frame(width:204,height:204)
                Circle().stroke(amber.opacity(0.16)).frame(width:164,height:164)
                Image(systemName:"laptopcomputer.and.iphone").font(.system(size:68,weight:.light)).foregroundStyle(amber)
            }.frame(maxWidth:.infinity).padding(.top,20).accessibilityHidden(true)
            Text("Pair your Mac").font(.largeTitle.bold())
            step(1,"Connect both devices to the same Wi-Fi network.")
            step(2,"Open Dimmer Mac from the sun icon in the menu bar. Choose Show pairing code.")
            step(3,"Scan the code here and allow Local Network access.")
            if manual {
                TextField("32-character code",text:$code).font(.body.monospaced()).focused($entering)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding().background(tile,in:RoundedRectangle(cornerRadius:16))
                Button("Connect") { link.save(code) }.buttonStyle(Primary()).disabled(code.isEmpty)
                Button("Back to scanner") { manual = false }.frame(maxWidth:.infinity)
            } else {
                Button {
                    Task {
                        guard DataScannerViewController.isSupported, await AVCaptureDevice.requestAccess(for:.video),
                              DataScannerViewController.isAvailable else {
                            manual = true
                            link.error = "Camera unavailable. Allow camera access in Settings or enter the code manually."
                            return
                        }
                        scan = true
                    }
                } label: { Label("Scan pairing code",systemImage:"qrcode.viewfinder") }.buttonStyle(Primary())
                Button("Enter code manually") { manual = true; entering = true }.frame(maxWidth:.infinity)
            }
        }.sheet(isPresented:$scan) {
            NavigationStack {
                Scanner { value in
                    scan = false
                    if let value { link.save(value) } else { manual = true }
                }.navigationTitle("Scan the Mac code").navigationBarTitleDisplayMode(.inline)
                    .toolbar { Button("Cancel") { scan = false } }
            }
        }
    }
    func step(_ n:Int,_ text:String) -> some View {
        HStack(alignment:.top,spacing:14) {
            Text(String(n)).font(.subheadline.bold()).foregroundStyle(amber).frame(width:26,height:26)
                .background(amber.opacity(0.13),in:Circle())
            Text(text).fixedSize(horizontal:false,vertical:true).foregroundStyle(.white.opacity(0.82))
        }
    }
}
