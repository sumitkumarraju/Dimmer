import SwiftUI

enum ToolMode:String,CaseIterable {
    case pointer = "Pointer", drag = "Drag", scroll = "Scroll"
    var icon:String {
        switch self {
        case .pointer: return "cursorarrow"
        case .drag: return "hand.draw"
        case .scroll: return "arrow.up.arrow.down"
        }
    }
}

struct DesktopCanvas:UIViewRepresentable {
    let image:VideoSurface
    let mode:ToolMode
    let send:(DesktopAction)->Void

    func makeUIView(context:Context) -> ZoomSurface { ZoomSurface(image) }
    func updateUIView(_ surface:ZoomSurface, context:Context) {
        surface.mode = mode
        surface.send = send
        surface.update(image)
    }
}

final class ZoomSurface:UIScrollView,UIScrollViewDelegate {
    var mode = ToolMode.pointer
    var send: ((DesktopAction)->Void)?
    private let picture:VideoSurface
    private var previous = CGSize.zero
    private var ratio = 1.0
    private var draggingMouse = false
    private var scrollStart = CGPoint.zero
    init(_ image:VideoSurface) {
        picture = image
        super.init(frame:.zero)
        delegate = self
        maximumZoomScale = 5
        minimumZoomScale = 1
        contentInsetAdjustmentBehavior = .never
        panGestureRecognizer.minimumNumberOfTouches = 2
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        addSubview(picture)
        picture.isUserInteractionEnabled = true
        picture.accessibilityLabel = "Mac desktop"
        picture.isAccessibilityElement = true
        picture.accessibilityTraits = .image
        let single = UITapGestureRecognizer(target:self,action:#selector(tap(_:)))
        let twice = UITapGestureRecognizer(target:self,action:#selector(tap(_:)))
        twice.numberOfTapsRequired = 2
        let right = UILongPressGestureRecognizer(target:self,action:#selector(hold(_:)))
        let pan = UIPanGestureRecognizer(target:self,action:#selector(pointerPan(_:)))
        pan.maximumNumberOfTouches = 1
        single.require(toFail:twice)
        for r in [single,twice,right,pan] { picture.addGestureRecognizer(r) }
    }
    required init?(coder:NSCoder) { fatalError() }
    func update(_ image:VideoSurface) {
        guard image.size.width > 0, image.size.height > 0 else {return}
        let next = image.size.width/image.size.height
        if ratio != next { ratio = next; previous = .zero; setNeedsLayout() }
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        if previous != bounds.size && bounds.width > 0 && bounds.height > 0 && ratio > 0 && ratio.isFinite {
            previous = bounds.size
            setZoomScale(1,animated:false)
            let width = min(bounds.width,bounds.height * ratio)
            picture.frame = CGRect(x:0,y:0,width:width,height:width / ratio)
            contentSize = picture.frame.size
            centerContent()
        }
    }
    private func centerContent() {
        let x = max(0,(bounds.width-contentSize.width)/2)
        let y = max(0,(bounds.height-contentSize.height)/2)
        contentInset = UIEdgeInsets(top:y,left:x,bottom:y,right:x)
    }
    func viewForZooming(in scrollView:UIScrollView) -> UIView? { picture }
    func scrollViewDidZoom(_ scrollView:UIScrollView) { centerContent() }

    private func event(_ kind:DesktopAction.Kind, _ point:CGPoint, dy:Int = 0) {
        let x = min(1,max(0,point.x / max(1,picture.bounds.width)))
        let y = min(1,max(0,point.y / max(1,picture.bounds.height)))
        send?(.init(kind:kind,x:x,y:y,dy:dy))
    }
    @objc private func tap(_ r:UITapGestureRecognizer) {
        event(r.numberOfTapsRequired == 2 ? .twice : .click,r.location(in:picture))
    }
    @objc private func hold(_ r:UILongPressGestureRecognizer) {
        if r.state == .began {
            UIImpactFeedbackGenerator(style:.light).impactOccurred()
            event(.right,r.location(in:picture))
        }
    }
    @objc private func pointerPan(_ r:UIPanGestureRecognizer) {
        let p = r.location(in:picture)
        let delta = r.translation(in:picture)
        if r.state == .began {
            scrollStart = CGPoint(x:p.x-delta.x,y:p.y-delta.y)
            if mode == .drag { event(.down,scrollStart); draggingMouse = true }
        }
        if r.state == .began || r.state == .changed {
            if draggingMouse { event(.drag,p) }
            else if mode == .scroll {
                event(.scroll,scrollStart,dy:min(1200,max(-1200,Int(delta.y*3))))
                r.setTranslation(.zero,in:picture)
            } else { event(.move,p) }
        } else if draggingMouse {
            event(.up,p)
            draggingMouse = false
        }
    }
}
