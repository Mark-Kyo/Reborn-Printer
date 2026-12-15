// Run the bundled phone script with a minimal in-memory DOM and mock API.
import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import {runInNewContext} from 'node:vm'
const html = readFileSync(new URL('../Resources/index.html',import.meta.url),'utf8')
const script = html.match(/<script>([\s\S]*?)<\/script>/)[1]
const strings = [...html.matchAll(/data-t="([^"]*)"/g)].map(m=>m[1].replaceAll('&amp;','&'))
assert.match(html, /id="colorRow" hidden/)
const button = () => ({setAttribute(name,value){this[name]=String(value)}})
for(const language of ['zh-Hans','en-US']) for(const sides of [[],['two-sided-long-edge'],['two-sided-short-edge'],['two-sided-long-edge','two-sided-short-edge']]){
  for(const defaultMode of [null,'monochrome','color']){
    const elements = Object.fromEntries([...html.matchAll(/\bid="([^"]+)"/g)].map(m=>[m[1],{value:''}]))
    const labels = strings.map(t=>({dataset:{t}}))
    for(const id of ['mode','edge','color']) elements[id].children=[button(),button()]
    const calls=[],bodies=[]
    let inspectID=0
    const info={printer:'Mock',sides,calibrated:!sides.length,colorSupported:!!defaultMode,colorDefault:defaultMode??'monochrome'}
    const env = {
      navigator:{language},location:{hash:'#TEST'},URLSearchParams,clearTimeout,
      sessionStorage:{getItem(){return null},removeItem(){}},
      document:{documentElement:{},getElementById:id=>elements[id],querySelectorAll:()=>labels},
      fetch:async (url,request)=>{
        bodies.push(request.body)
        const u = new URL(url,'http://localhost')
        calls.push(u)
        const data = u.pathname==='/api/info'?info:u.pathname==='/api/inspect'?{pages:2,file:'file'+(++inspectID)}:u.searchParams.get('proof')==='1'?{resume:'ticket',remaining:2}:{ok:true}
        return {status:200,json:async()=>data}
      }
    }
    await runInNewContext(script,env)
    assert.equal(elements.form.hidden,false)
    assert.equal(elements.colorRow.hidden,!defaultMode)
    assert.ok(labels.some(label=>label.textContent===(language.startsWith('zh')?'\u9ed1\u767d':'B&W')))
    const buttons=elements.color.children
    assert.equal(buttons[defaultMode==='color'?1:0]['aria-pressed'],'true')
    elements.file.files=[{name:'Sample.pdf',size:100}]
    await elements.file.onchange()
    assert.equal(elements.print.disabled,false)
    if(defaultMode)buttons[defaultMode==='color'?0:1].onclick()
    assert.equal(elements.duplex.disabled,false)
    assert.equal(elements.calibrate.hidden,true)
    elements.mode.children[1].onclick()
    if(sides.length===2)elements.edge.children[1].onclick()
    if(sides.length===1)assert.equal(elements.edge.children.filter(b=>b.disabled).length,1)
    elements.filter.value='range';elements.filter.onchange()
    elements.range.value='2,2'
    elements.range.oninput()
    assert.equal(elements.modeRow.hidden,true)
    assert.equal(elements.edgeRow.hidden,true)
    await elements.print.onclick()
    assert.equal(calls.at(-1).searchParams.get('mode'),'single')
    elements.form.hidden=false
    elements.filter.value='all';elements.filter.onchange()
    elements.range.value=''
    elements.range.oninput()
    assert.equal(elements.modeRow.hidden,false)
    assert.equal(elements.edgeRow.hidden,false)
    await elements.print.onclick()
    const last=calls.at(-1)
    assert.equal(last.pathname,'/api/print')
    assert.equal(last.searchParams.get('color'),defaultMode==='monochrome'?'color':'monochrome')
    assert.equal(last.searchParams.get('mode'),'duplex')
    assert.equal(last.searchParams.get('edge'),!sides.length?'left':sides.includes('two-sided-short-edge')?'short':'long')
    assert.equal(elements.done.hidden,false)
    elements.form.hidden=false
    await elements.file.onchange()
    elements.copies.value='0';elements.copies.oninput()
    assert.equal(elements.print.disabled,true)
    elements.copies.value='３';elements.copies.oninput()
    elements.proof.checked=true;elements.proof.onchange()
    assert.equal(elements.batch.hidden,false)
    elements.filter.value='exclude';elements.filter.onchange()
    elements.range.value='2';elements.range.oninput()
    await Promise.all([elements.print.onclick(),elements.print.onclick()])
    const proof=calls.at(-1)
    assert.equal(proof.searchParams.get('copies'),'3')
    assert.equal(proof.searchParams.get('filter'),'exclude')
    assert.equal(proof.searchParams.get('file'),'file2')
    assert.equal(bodies.at(-1),undefined)
    assert.equal(elements.trial.hidden,false)
    await Promise.all([elements.resume.onclick(),elements.resume.onclick()])
    assert.equal(calls.at(-1).searchParams.get('resume'),'ticket')
    assert.equal(calls.filter(x=>x.pathname==='/api/continue').length,1)
    assert.equal(elements.done.hidden,false)
  }
}
console.log('PASS phone script: single page and restored duplex settings, Chinese/English, hidden for monochrome, both defaults and changes before printing')
