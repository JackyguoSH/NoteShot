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
function fitInput(){
 if(!active)return
 const box=active.box
 box.style.height='0px'
 box.style.height=Math.max(box.scrollHeight+2,30)+'px'
 resize(current)
}
function flushInput(){
 if(!active)return
 const {box,before,after}=active
 let value=before+box.value+after
 if(value!==draft){draft=value;sendEdit('change',draft)}
 fitInput()
}
function repaint(){
 paper.innerHTML=renderBlocks(draft)
 alignTables(paper)
 if(draft===previous && output.children.length)paper.innerHTML=output.innerHTML
 resize(current)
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
  for(const key of ['fontSize','lineHeight','fontWeight','fontFamily','marginTop','marginBottom'])box.style[key]=style[key]
  if(el.matches('pre,table,.katex-display'))box.style.fontFamily='Menlo,monospace'
  el.replaceWith(box)
 }else paper.replaceChildren(box)
 box.oncompositionstart=()=>{composing=true}
 box.oncompositionend=()=>{composing=false;flushInput()}
 box.oninput=e=>{if(!composing&&!e.isComposing)flushInput();else fitInput()}
 box.onkeydown=e=>{
  if(composing||e.isComposing)return
  if(e.key==='Escape'||(e.metaKey&&e.key==='Enter')){e.preventDefault();finishBlock();return}
  if(box.selectionStart!==box.selectionEnd||e.shiftKey)return
  const prev=box.selectionStart===0&&['ArrowLeft','ArrowUp'].includes(e.key)
  const next=box.selectionEnd===box.value.length&&['ArrowRight','ArrowDown'].includes(e.key)
  if(!prev&&!next)return
  const pos=active.before.length
  e.preventDefault();finishBlock(false)
  const all=[...paper.querySelectorAll(':scope > [data-from]')]
  const target=prev?all.filter(t=>+t.dataset.from<pos).at(-1):all.find(t=>+t.dataset.from>pos)
  openBlock(target||all.find(t=>+t.dataset.from===pos),target?(prev?Infinity:0):(prev?0:Infinity))
 }
 fitInput()
 if(focus)box.focus({preventScroll:true})
 if(box.getBoundingClientRect().top>innerHeight-110)box.scrollIntoView({block:'center'})
 const caret=Math.min(offset??box.value.length,box.value.length)
 box.setSelectionRange(caret,caret)
 sendEdit('start',draft)
}
function beginInline(width,size,mode,theme){
 if(active){active.box.focus();return}
 if(!current||!draft.trim()){
  document.getElementById('start').style.display='none'
  viewport.style.display='block'
  paper.style.cssText='display:block;margin:0;transform-origin:top left;font-size:'+size+'px'
  paper.className=['','dark','clear'][mode];paper.dataset.theme=theme
  resize(width)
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
