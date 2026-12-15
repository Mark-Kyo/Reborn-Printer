import AppKit
import WebKit

// Exercise the actual layout and script on an isolated, in-memory test page.
// The mock transport has no access to the print bridge or its pairing tokens.
@main @MainActor struct LayoutTests {
    static func main() async throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let source = try String(contentsOfFile:"Resources/index.html",encoding:.utf8)
        for (width,height) in [(320,720),(390,844),(768,1024),(1280,800)] {
            for language in ["zh-Hans","en-US"] {
                let config = WKWebViewConfiguration()
                config.websiteDataStore = .nonPersistent()
                let size = NSRect(x:0,y:0,width:width,height:height)
                let view = WKWebView(frame:size,configuration:config)
                let window = NSWindow(contentRect:size,styleMask:.borderless,backing:.buffered,defer:false)
                window.isReleasedWhenClosed = false
                window.contentView = view
                window.display()
                let mock = """
                <script>
                Object.defineProperty(navigator,'language',{value:'\(language)'})
                window.fetch=async()=>({status:200,json:async()=>({printer:'Example Printer',calibrated:true,
                  sides:['one-sided','two-sided-long-edge','two-sided-short-edge'],colorSupported:true,colorDefault:'color'})})
                </script>
                """
                let html = source.replacingOccurrences(of:"<script>",with:mock+"<script>")
                    .replacingOccurrences(of:"location.hash.slice(1)",with:"'DEMO'")
                view.loadHTMLString(html,baseURL:nil)
                for _ in 0..<100 {
                    try await Task.sleep(nanoseconds:50_000_000)
                    if !view.isLoading, (try? await view.evaluateJavaScript("document.getElementById('form')?.hidden===false")) as? Bool == true { break }
                }
                let passed = try await view.evaluateJavaScript("""
                (()=>{
                   const q = id=>document.getElementById(id)
                   if(q('form').hidden || q('duplex').disabled || q('colorRow').hidden)return false
                   q('duplex').click()
                   q('more').click();q('more').click()
                   q('proof').click()
                   q('filter').value='exclude';q('filter').onchange()
                   q('range').value='2, 4'
                   q('range').blur()
                   pageCount=5;pdf={name:"Sample.pdf"}
                   q('filename').textContent='Sample.pdf'
                   q('details').textContent=zh?'共 5 页':'5 pages'
                   q('pick').classList.add('loaded')
                   update()
                   if(q('batch').hidden||q('print').disabled||selected()!==3||copies()!==3||q('meta').textContent.includes('占位点'))return false
                   q('manual').click()
                   if(autoDuplex||(!q('meta').textContent.includes('占位点')&&zh))return false
                   const x=q('options').getBoundingClientRect(),y=q('upload').getBoundingClientRect()
                   const wide=window.innerWidth>=760
                   return !q('edgeRow').hidden && document.documentElement.scrollWidth<=window.innerWidth &&
                     (wide ? x.left>=y.right : x.top>=y.bottom) &&
                     Array.from(document.querySelectorAll('.switches button')).every(b=>b.clientWidth>=b.scrollWidth-1)
                })()
                """) as? Bool
                guard passed == true else {
                    print("Layout failure",width,language,try await view.evaluateJavaScript("[document.documentElement.scrollWidth,window.innerWidth,document.getElementById('form').hidden]"))
                    exit(1)
                }
                print("PASS WebKit",width,height,language)
                if CommandLine.arguments.count > 1 && [320,390,1280].contains(width) {
                    try await Task.sleep(nanoseconds:200_000_000)
                    let image = try await view.takeSnapshot(configuration:nil)
                    let data = NSBitmapImageRep(data:image.tiffRepresentation!)!.representation(using:.png,properties:[:])!
                    let path = URL(fileURLWithPath:CommandLine.arguments[1]).appendingPathComponent("web-\(width)-\(language).png")
                    try data.write(to:path)
                }
                let guided = try await view.evaluateJavaScript("""
                (()=>{
                   show('wait')
                   const g=document.getElementById('guide'), paper=g.querySelector('.sheet')
                   for(const up of [true,false])for(const near of [true,false]){
                     updateGuide(false,up,near)
                     if(!g.hidden)return false
                     updateGuide(true,up,near)
                     const running=paper.getAnimations()[0]
                     updateGuide(true,up,near)
                     if(g.hidden||paper.getAnimations()[0]!==running)return false
                     for(const a of g.getAnimations({subtree:true}))a.finish()
                     const matrix=new DOMMatrix(getComputedStyle(paper).transform)
                     const printed=Number(getComputedStyle(paper,'::after').opacity)===1
                     if(printed!==up || (matrix.m22>0)!==near || (matrix.m33>0)!==up)return false
                     if(document.documentElement.scrollWidth>window.innerWidth)return false
                     document.getElementById('replay').click()
                   }
                   return true
                })()
                """) as? Bool
                guard guided == true else { print("Reload layout failure",width,language); exit(1) }
                print("PASS all four reload orientations and replay",width,language)
                window.close()
            }
        }
    }
}
