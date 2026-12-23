// PocketGlide original artwork. Run with swift Scripts/render-identity.swift on macOS.
import AppKit
import ImageIO
import UniformTypeIdentifiers

let app = "Examples/CellUseDemo/"
let shared = "Examples/SharedBrand/Brand.xcassets/"
let wing = [[164,509],[853,240],[621,810],[472,581],[344,696],[350,565]]
let facets = [
    ([[164,509],[853,240],[350,565]], 0xF1FCFA),
    ([[350,565],[853,240],[344,696]], 0x37BBD0),
    ([[344,696],[472,581],[532,626]], 0x1986A9),
    ([[472,581],[853,240],[621,810]], 0x6AF3D1)
]
func color(_ rgb:Int) -> CGColor {
    CGColor(red:CGFloat(rgb >> 16)/255,green:CGFloat((rgb >> 8) & 255)/255,
            blue:CGFloat(rgb & 255)/255,alpha:1)
}
func point(_ a:[Int]) -> CGPoint { CGPoint(x:a[0],y:a[1]) }
func render(_ path:String, width:Int, full:Bool) throws {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let g = CGContext(data:nil,width:width,height:width,bitsPerComponent:8,bytesPerRow:0,
                      space:space,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
    g.translateBy(x:0,y:CGFloat(width))
    g.scaleBy(x:CGFloat(width)/1024,y:-CGFloat(width)/1024)
    let gradient = CGGradient(colorsSpace:space,colors:[color(0x125872),color(0x0B2443),color(0x100F30)] as CFArray,
                              locations:[0,0.6,1])!
    g.drawLinearGradient(gradient,start:.zero,end:CGPoint(x:620,y:1024),options:[.drawsAfterEndLocation])
    if !full {
        g.translateBy(x:512,y:512)
        g.scaleBy(x:0.79,y:0.79)
        g.translateBy(x:-512,y:-512)
    }
    g.setFillColor(color(0xFFB65A))
    g.fillEllipse(in:CGRect(x:296,y:238,width:132,height:132))
    g.setLineJoin(.round)
    for (points, rgb) in facets {
        g.beginPath()
        g.addLines(between:points.map(point))
        g.closePath()
        g.setFillColor(color(rgb))
        g.setStrokeColor(color(rgb))
        g.setLineWidth(14)
        g.drawPath(using:.fillStroke)
    }
    let url = URL(fileURLWithPath:path)
    let out = CGImageDestinationCreateWithURL(url as CFURL,UTType.png.identifier as CFString,1,nil)!
    CGImageDestinationAddImage(out,g.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(out))
}
try render(app+"App.xcassets/PocketGlideApp.appiconset/PocketGlide.png",width:1024,full:true)
try render(app+"PocketGlideHero.png",width:1024,full:false)
try render(shared+"PocketGlideIcon.imageset/PocketGlideSmall.png",width:384,full:true)
let points = wing.map { "\($0[0]),\($0[1])" }.joined(separator:" ")
let svg = """
<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">
<circle cx="362" cy="304" r="66"/>
<polygon points="\(points)" stroke="black" stroke-width="14" stroke-linejoin="round"/>
</svg>
"""
try svg.write(toFile:shared+"PocketGlideMark.imageset/PocketGlideMark.svg",atomically:true,encoding:.utf8)
