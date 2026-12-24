// sheet out.png cols cellW cellH files...   contact sheet
import AppKit
let a=CommandLine.arguments; let c=Int(a[2])!,w=Int(a[3])!,h=Int(a[4])!; let f=Array(a[5...]); let rows=(f.count+c-1)/c
let x=CGContext(data:nil,width:c*w,height:rows*h,bitsPerComponent:8,bytesPerRow:0,space:CGColorSpace(name:CGColorSpace.sRGB)!,bitmapInfo:CGImageAlphaInfo.noneSkipLast.rawValue)!
x.interpolationQuality = .high
for (i,p) in f.enumerated(){ guard let s=CGImageSourceCreateWithURL(URL(fileURLWithPath:p) as CFURL,nil),let im=CGImageSourceCreateImageAtIndex(s,0,nil) else{continue}
 x.draw(im,in:CGRect(x:(i%c)*w,y:(rows-1-i/c)*h,width:w-4,height:h-4)) }
let r=NSBitmapImageRep(cgImage:x.makeImage()!); try! r.representation(using:.png,properties:[:])!.write(to:URL(fileURLWithPath:a[1]))
