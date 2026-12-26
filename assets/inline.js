let active=null, draft='', composing=false
const sendEdit=(kind,text)=>window.webkit.messageHandlers.inlineEdit.postMessage([kind,text])
function renderBlocks(src){
 const env={},tokens=md.parse(src,env),lines=src.split('\n'),starts=[0]
 for(const line of lines)starts.push(starts.at(-1)+line.length+1)
 let html=''
 for(let i=0;i<tokens.length;){
  const t=tokens[i],start=i++
  if(t.nesting===1)while(i<tokens.length && !(tokens[i++].level===0&&tokens[i-1].nesting===-1)){}
  const part=md.renderer.render(tokens.slice(start,i),md.options,env)
  if(!t.map){html+=part;continue}
  let end=Math.min(src.length,starts[t.map[1]]-1)
  while(end>starts[t.map[0]]&&src[end-1]==='\n')end--
  html+=part.replace(/^\s*<([a-z0-9]+)/i,(_,tag)=>'<'+tag+' data-from="'+starts[t.map[0]]+'" data-to="'+end+'"')
 }
 return html
}
function measureInput(){
 const box=active.box
 box.style.height='0px'
 box.style.height=Math.max(box.scrollHeight,Math.ceil(parseFloat(getComputedStyle(box).lineHeight)))+'px'
}
function flushInput(){
 if(!active)return
 const {box,before,after}=active
 let value=before+box.value+after
 if(value!==draft){draft=value;sendEdit('change',draft)}
 resize(current,true)
}
function repaint(){
 paper.innerHTML=renderBlocks(draft)
 alignTables(paper)
 if(draft===previous && output.children.length)paper.innerHTML=output.innerHTML
 resize(current,true)
}
function finishBlock(exit=true){
 if(!active)return
 flushInput()
 active=null;composing=false
 repaint()
 if(exit)sendEdit('done',draft)
}
function openBlock(el,offset,focus=true){
 const start=el?+el.dataset.from:0,end=el?+el.dataset.to:draft.length
 const box=document.createElement('textarea')
 box.className='inline-source'
 box.setAttribute('aria-label','编辑当前段落 Markdown')
 box.spellcheck=false;box.autocapitalize='off';box.setAttribute('autocorrect','off')
 box.value=draft.slice(start,end)
 active={box,originalLength:draft.length,before:draft.slice(0,start),after:draft.slice(end)}
 if(el){
  const style=getComputedStyle(el)
  const base=getComputedStyle(paper)
  box.style.fontSize=parseFloat(style.fontSize)/parseFloat(base.fontSize)+'em'
  if(style.lineHeight!==base.lineHeight)box.style.lineHeight=parseFloat(style.lineHeight)/parseFloat(style.fontSize)
  for(const key of ['fontWeight','marginTop','marginBottom'])box.style[key]=style[key]
  if(el.matches('pre,table,.katex-display'))box.style.fontFamily='Menlo,monospace'
  el.replaceWith(box)
 }else paper.replaceChildren(box)
 box.oncompositionstart=()=>{composing=true}
 box.oncompositionend=()=>{composing=false;flushInput()}
 box.oninput=e=>{if(!composing&&!e.isComposing)flushInput();else resize(current,true)}
 box.onkeydown=e=>{
  if(composing||e.isComposing)return
  if(e.key==='Escape'||(e.metaKey&&e.key==='Enter')){e.preventDefault();finishBlock();return}
  if(box.selectionStart!==box.selectionEnd||e.shiftKey)return
  const prev=box.selectionStart===0&&['ArrowLeft','ArrowUp'].includes(e.key)
  const next=box.selectionEnd===box.value.length&&['ArrowRight','ArrowDown'].includes(e.key)
  if(!prev&&!next)return
  // Let WebKit keep the selection and undo stack at document boundaries.
  if((prev&&!active.before.trim())||(next&&!active.after.trim()))return
  const pos=active.before.length
  e.preventDefault();finishBlock(false)
  const all=[...paper.querySelectorAll(':scope > [data-from]')]
  const target=prev?all.filter(t=>+t.dataset.from<pos).at(-1):all.find(t=>+t.dataset.from>pos)
  openBlock(target||all.find(t=>+t.dataset.from===pos),target?(prev?Infinity:0):(prev?0:Infinity))
 }
 resize(current,true)
 if(focus)box.focus({preventScroll:true})
 if(box.getBoundingClientRect().top>innerHeight-110)box.scrollIntoView({block:'center'})
 const caret=Math.min(offset??box.value.length,box.value.length)
 box.setSelectionRange(caret,caret)
 sendEdit('start',draft)
}
function beginInline(width,size,mode,theme){
 if(active){active.box.focus();return}
 if(!current||!draft.trim()){
  stylePreview(width,size,mode,theme)
 }
 const nodes=[...paper.querySelectorAll(':scope > [data-from]')]
 openBlock(nodes.find(n=>n.getBoundingClientRect().bottom>50)||nodes[0],0)
}
paper.addEventListener('click',e=>{
 if(e.target===active?.box)return
 e.preventDefault()
 if(!getSelection().isCollapsed)return
 const node=e.target.closest('[data-from]')
 if(!node){if(active)finishBlock();else beginInline(current,17,0,0);return}
 const r=document.caretRangeFromPoint?.(e.clientX,e.clientY)
 let offset
 if(r&&node.contains(r.startContainer)){
  const range=document.createRange()
  range.selectNodeContents(node);range.setEnd(r.startContainer,r.startOffset)
  const raw=draft.slice(+node.dataset.from,+node.dataset.to)
  const prefix=range.toString()
  const index=raw.indexOf(node.textContent)
  offset=index>=0?index+prefix.length:prefix.length
  if(index<0&&r.startContainer.nodeType===3){
   const at=raw.indexOf(r.startContainer.data)
   if(at>=0)offset=at+r.startOffset
  }
 }
 let target=node
 if(active){
  const top=node.getBoundingClientRect().top
  const at=+node.dataset.from+ (node.compareDocumentPosition(active.box)&Node.DOCUMENT_POSITION_PRECEDING?draft.length-active.originalLength:0)
  finishBlock(false)
  const nodes=[...paper.querySelectorAll(':scope > [data-from]')]
  target=nodes.find(n=>+n.dataset.from===at)||nodes.find(n=>+n.dataset.from<=at&&+n.dataset.to>=at)
  if(target)viewport.scrollTop+=target.getBoundingClientRect().top-top
 }
 openBlock(target,offset)
})
viewport.addEventListener('click',e=>{if(e.target===viewport&&active)finishBlock()})

// Markdown has no underline delimiter. Recognize only literal, attribute-free
// underline tags and keep markdown-it's general HTML handling disabled.
md.inline.ruler.before('html_inline','underline',(state,silent)=>{
 if(!state.src.startsWith('<u>',state.pos))return false
 const begin=state.pos+3,end=state.src.indexOf('</u>',begin)
 if(end<begin || end+4>state.posMax)return false
 if(!silent){
  state.push('u_open','u',1)
  state.pos=begin
  const limit=state.posMax
  state.posMax=end
  state.md.inline.tokenize(state)
  state.posMax=limit
  state.push('u_close','u',-1)
 }
 state.pos=end+4
 return true
})

function formatMarkdown(command){
 if(!active || composing)return false
 const {box}=active
 const value=box.value
 let start=box.selectionStart,end=box.selectionEnd
 const direction=box.selectionDirection
 box.focus({preventScroll:true})

 // Go through WebKit's editing command so a format change is undoable.
 function replace(from,to,text,a,b){
  box.setSelectionRange(from,to)
  if(!document.execCommand('insertText',false,text)){
   box.setRangeText(text,from,to,'end')
  }
  box.setSelectionRange(from+a,from+b,direction)
  flushInput()
  return true
 }

 if(/^[0-6]$/.test(command)||['ordered','bullet','quote'].includes(command)){
  const from=value.slice(0,start).lastIndexOf('\n')+1
  const stop=value.indexOf('\n',Math.max(start,end-1))
  const to=stop<0?value.length:stop
  const lines=value.slice(from,to).split('\n')
  const prefix={ordered:/^\d+[.)]\s+/,bullet:/^[-+*]\s+/,quote:/^>\s?/}[command]
  const heading=prefix?null:'#'.repeat(Number(command))
  const remove=prefix && lines.every(line=>!line.trim() || prefix.test(line.trimStart())) && lines.some(line=>line.trim())
  let number=0,caret=start-from
  const result=lines.map((line,i)=>{
   if(!line.trim() && lines.length>1)return line
   const indent=line.match(/^\s*/)[0], body=line.slice(indent.length)
   let mark='',rest=body
   if(heading!==null){
    rest=body.replace(/^#{1,6}(?:\s+|$)/,'')
    mark=heading?heading+' ':''
   }else if(command==='quote'){
    if(remove)rest=body.replace(prefix,'')
    else mark='> '
   }else{
    rest=body.replace(/^(?:[-+*]|\d+[.)])\s+/,'')
    if(!remove)mark=command==='bullet'?'- ':(++number)+'. '
   }
   if(i===0)caret=Math.max(indent.length+mark.length,caret+mark.length+rest.length-body.length)
   return indent+mark+rest
  }).join('\n')
  if(result===value.slice(from,to))return true
  return start===end ? replace(from,to,result,caret,caret) : replace(from,to,result,0,result.length)
 }

 if(start!==end){
  const selected=value.slice(start,end)
  if(!selected.trim())return false
  start+=selected.length-selected.trimStart().length
  end-=selected.length-selected.trimEnd().length
 }
 const text=value.slice(start,end)
 if(command==='link'){
  const label=text||'链接文字',url='https://'
  const pos=label.length+3
  return replace(start,end,'['+label+']('+url+')',text?pos:1,text?pos+url.length:label.length+1)
 }

 const markers={bold:'**',italic:'*',underline:'<u>',strike:'~~',code:'`'}
 let open=markers[command],close=command==='underline'?'</u>':open
 if(!open)return false
 if(command==='code' && text.includes('`')){
  const length=Math.max(...text.match(/`+/g).map(run=>run.length))+1
  open=close='`'.repeat(length)
  if(text.startsWith('`')||text.endsWith('`')){open+=' ';close=' '+close}
 }
 const left=value.slice(0,start),right=value.slice(end)
 // One star toggles italic, two toggle bold, three allow either to be removed.
 function marked(a,b){
  if(!a.endsWith(open)||!b.startsWith(close))return false
  if(command!=='italic')return true
  return a.match(/\*+$/)[0].length%2===1 && b.match(/^\*+/)[0].length%2===1
 }
 if(marked(left,right)){
  return replace(start-open.length,end+close.length,text,0,text.length)
 }
 if(command==='code' && text.startsWith('`')){
  const ticks=text.match(/^`+/)[0]
  if(text.endsWith(ticks) && text.length>2*ticks.length){
   const inner=text.slice(ticks.length,-ticks.length)
   return replace(start,end,inner,0,inner.length)
  }
 }
 if(text.length>=open.length+close.length && marked(text,text)){
  const inner=text.slice(open.length,-close.length)
  return replace(start,end,inner,0,inner.length)
 }
 if(!text && right.startsWith(close) && left.includes(open)){
  box.setSelectionRange(start+close.length,start+close.length)
  return true
 }
 return replace(start,end,open+text+close,open.length,open.length+text.length)
}
