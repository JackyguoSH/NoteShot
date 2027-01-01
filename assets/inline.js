let active=null, draft='', composing=false
const sendEdit=(kind,text)=>window.webkit.messageHandlers.inlineEdit.postMessage([kind,text])
// A copied numbered section may include unindented lines in the same
// Markdown paragraph. Keep those lines flush with the following paragraphs.
function alignOrderedList(block,lines){
 const list=block[0]
 const items=block.filter(t=>t.type==='list_item_open'&&t.level===1)
 const line=list.map[0]
 if(items.length===1 && block[2]?.type==='paragraph_open' && block[2].hidden &&
    block[2].map[1]>line+1 && /^\S/.test(lines[line+1])){
  list.attrJoin('class','numbered-section')
  return
 }
 const first=Number(list.attrGet('start')??1)
 const digits=String(first+items.length-1).length
 list.attrSet('style','--number-width:'+digits+'ch')
 items.forEach((item,i)=>item.attrSet('data-number',String(first+i)))
}
function renderBlocks(src){
 const env={},tokens=md.parse(src,env),lines=src.split('\n'),starts=[0]
 for(const line of lines)starts.push(starts.at(-1)+line.length+1)
 let html=''
 for(let i=0;i<tokens.length;){
  const t=tokens[i],start=i++
  if(t.nesting===1)while(i<tokens.length && !(tokens[i++].level===0&&tokens[i-1].nesting===-1)){}
  const block=tokens.slice(start,i)
  if(t.type==='ordered_list_open')alignOrderedList(block,lines)
  if(t.map)for(const item of block){
   if(item.type==='list_item_open'&&item.map)item.attrSet('data-marker',starts[item.map[0]]-starts[t.map[0]])
  }
  if(t.type==='table_open')markTableCells(block,lines,starts)
  if(t.map)markInlineMath(block,src.slice(starts[t.map[0]],starts[t.map[1]]))
  const part=md.renderer.render(block,md.options,env)
  if(!t.map){html+=part;continue}
  let end=Math.min(src.length,starts[t.map[1]]-1)
  while(end>starts[t.map[0]]&&src[end-1]==='\n')end--
  html+=part.replace(/^\s*<([a-z0-9]+)/i,(_,tag)=>'<'+tag+' data-from="'+starts[t.map[0]]+'" data-to="'+end+'"')
 }
 return html
}
function measureInput(){
 if(active.span)return
 const box=active.box
 box.style.height='0px'
 box.style.height=Math.max(box.scrollHeight,Math.ceil(parseFloat(getComputedStyle(box).lineHeight)))+'px'
}
function flushInput(type){
 if(!active)return
 if(active.cell)normalizeCell(active.box)
 const value=editSource()
 if(value!==draft){
  saveEdit(value,type)
  revealRange()
  draft=value
  sendEdit('change',draft)
 }
 active.pending=null
 updateFormula()
 resize(current,true)
}
function repaint(){
 // Navigating unchanged paragraphs or cells can reuse the measured output.
 if(draft===previous && output.children.length)paper.innerHTML=output.innerHTML
 else{
  paper.innerHTML=renderBlocks(draft)
  alignTables(paper)
  if(typeof fitTypography==='function')fitTypography(paper)
 }
 resize(current,true)
}
function finishBlock(exit=true){
 if(!active)return
 restoreEditor()
 flushInput()
 clearHighlight();extending=null
 active=null;composing=false
 repaint()
 if(exit)sendEdit('done',draft)
}
function openBlock(el,offset,focus=true,span=null,cell=null,inlineMath=false){
 let start=span?span.start:el?+el.dataset.from:0,end=span?span.end:el?+el.dataset.to:draft.length
 if(cell){
  end=start+Number(cell.dataset.cellEnd)
  start+=Number(cell.dataset.cellStart)
 }
 const box=document.createElement('textarea')
 box.className='inline-source'
 box.setAttribute('aria-label','编辑 Markdown')
 box.spellcheck=false;box.autocapitalize='off';box.setAttribute('autocorrect','off')
 box.value=draft.slice(start,end)
 const display=el?.matches('.katex-display')
 active={box,span,cell,display,code:el?.matches('pre'),owner:++edits.owner,
         originalLength:draft.length,before:draft.slice(0,start),after:draft.slice(end)}
 if(cell){
  box.setAttribute('aria-label','编辑第'+(cell.parentElement.rowIndex+1)+'行第'+(cell.cellIndex+1)+'列')
  active.fill=' | '.repeat(Number(cell.dataset.fill||0))
  cell.replaceChildren(box)
 }else if(span){
  box.classList.add('range-owner')
  span.blocks[0].before(box)
 }else if(el){
  const style=getComputedStyle(el)
  const base=getComputedStyle(paper)
  box.style.fontSize=parseFloat(style.fontSize)/parseFloat(base.fontSize)+'em'
  if(style.lineHeight!==base.lineHeight)box.style.lineHeight=parseFloat(style.lineHeight)/parseFloat(style.fontSize)
  for(const key of ['fontWeight','marginTop','marginBottom'])box.style[key]=style[key]
  if(el.matches('pre,table,.katex-display'))box.style.fontFamily='Menlo,monospace'
  el.replaceWith(box)
 }else paper.replaceChildren(box)
 if(display||inlineMath){
  const preview=document.createElement('div')
  preview.className='formula-preview'
  preview.setAttribute('aria-live','polite')
  active.preview=preview
  box.after(preview)
  if(display)box.classList.add('math-source')
  updateFormula()
 }
 box.onbeforeinput=e=>{
  if(e.inputType==='historyUndo'||e.inputType==='historyRedo'){
   e.preventDefault()
   stepEditHistory(e.inputType==='historyRedo')
  }else rememberEdit()
 }
 box.oncompositionstart=()=>{rememberEdit();revealRange();composing=true}
 box.oncompositionend=()=>{composing=false;flushInput()}
 box.oninput=e=>{if(!composing&&!e.isComposing)flushInput(e.inputType);else resize(current,true)}
 box.onkeydown=e=>{
  if(composing||e.isComposing)return
  if(handleEditorKey(e)){e.preventDefault();return}
  if(e.key==='Escape'||(e.metaKey&&e.key==='Enter')){e.preventDefault();finishBlock();return}
  if(e.metaKey&&!e.ctrlKey&&!e.altKey){
   if(e.key.toLowerCase()==='z'){e.preventDefault();stepEditHistory(e.shiftKey);return}
   if(e.key.toLowerCase()==='a'){e.preventDefault();selectDocument();return}
   if(e.key==='ArrowDown'||e.key==='ArrowUp'){
    e.preventDefault();jumpDocument(e.key==='ArrowDown',e.shiftKey);return
   }
  }
  const head=box.selectionDirection==='backward'?box.selectionStart:box.selectionEnd
  const left=head===0 && active.before && ['ArrowLeft','ArrowUp','Backspace'].includes(e.key)
  const right=head===box.value.length && active.after && ['ArrowRight','ArrowDown','Delete'].includes(e.key)
  if((left||right)&&!e.altKey&&!e.ctrlKey&&!e.metaKey){
   const join=fieldStart()+head
   const prev=join-(active.before.match(/\n+$/)?.[0].length||0)
   const next=join+(active.after.match(/^\n+/)?.[0].length||0)
   if(e.shiftKey&&e.key.startsWith('Arrow')){
    e.preventDefault()
    const pos=e.key==='ArrowUp'?draft.lastIndexOf('\n',prev-1)+1:
     e.key==='ArrowDown'?draft.indexOf('\n',next):left?prev:next
    setRange(anchorOffset(),pos<0?draft.length:pos)
    return
   }
   if(box.selectionStart===box.selectionEnd&&(e.key==='Backspace'||e.key==='Delete')){
    const boundary=left?prev:next
    if(join!==boundary){
     e.preventDefault()
     setRange(join,boundary)
     document.execCommand('delete')
    }
    return
   }
  }
 }
 resize(current,true)
 if(focus)box.focus({preventScroll:true})
 if(!span&&box.getBoundingClientRect().top>innerHeight-110)box.scrollIntoView({block:'center'})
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
// All positions are UTF-16 offsets in draft, including the Markdown delimiters.
// Blocks below a live edit still carry their pre-edit source coordinates.
function sourceStart(el){
 const below=active && !active.span && (el.compareDocumentPosition(active.mirror||active.box)&Node.DOCUMENT_POSITION_PRECEDING)
 return +el.dataset.from+(below?draft.length-active.originalLength:0)
}
function liveOffset(el){
 if(!active?.cell)return 0
 const editor=active.mirror||active.box
 const table=active.cell.closest('table')
 if(!table?.contains(el))return 0
 const follows=el.compareDocumentPosition(editor)&Node.DOCUMENT_POSITION_PRECEDING
 return el===table||follows?draft.length-active.originalLength:0
}
function textRuns(el){
 const start=sourceStart(el),end=start+(+el.dataset.to-Number(el.dataset.from))+liveOffset(el)
 const walker=document.createTreeWalker(el,NodeFilter.SHOW_TEXT)
 const runs=[]
 let pos=start,cell=null
 for(let n=walker.nextNode();n;n=walker.nextNode()){
  if(n.parentElement.closest('.formula-preview'))continue
  const tex=n.parentElement.closest('[data-tex-end]')
  if(tex){
   pos=Math.max(pos,start+Number(tex.dataset.texEnd)+liveOffset(tex))
   continue
  }
  // markdown-it emits formatting newlines between tags, e.g. <ol>\n<li>.
  // Consuming one as a source newline skips the entire first line of a list.
  if(n.parentElement.closest('.katex')||!n.length||(n.data.includes('\n')&&!n.data.trim()))continue
  const field=n.parentElement.closest('[data-cell-start]')
  if(field&&cell!==field){
   cell=field
   pos=Math.max(pos,start+Number(cell.dataset.cellStart)+liveOffset(cell))
  }
  // After <br> the DOM has a newline but omits list indentation.
  // Align the visible text and keep offsets relative to the full DOM node.
  const skip=n.previousSibling?.nodeName==='BR'&&n.data.startsWith('\n')?1:0
  const at=draft.indexOf(n.data.slice(skip),pos+skip)-skip
  if(at<0||at+n.length>end)continue
  runs.push({node:n,from:at,to:at+n.length})
  pos=at+n.length
 }
 return runs
}
function sourcePoint(node,offset,includeSyntax=false,edge='end'){
 // Dragging from the paper margin gives a child boundary, not a text node.
 if(node===paper){
  const after=paper.childNodes[offset],before=paper.childNodes[offset-1]
  const editor=active?.mirror||active?.box
  if(editor&&after===editor)return active.before.length
  if(editor&&before===editor)return draft.length-active.after.length
  for(let n=after;n;n=n.nextSibling)if(n.dataset?.from!==undefined)return sourceStart(n)
  return draft.length
 }
 if(active?.mirror?.contains(node)&&!active.mirror.hasAttribute('data-from')){
  return fieldStart()+(node===active.mirror&&offset?active.box.value.length:offset)
 }
 const el=(node.nodeType===3?node.parentElement:node).closest('[data-from]')
 if(!el||!paper.contains(el))return null
 const start=sourceStart(el),end=start+(+el.dataset.to-Number(el.dataset.from))+liveOffset(el)
 const tex=(node.nodeType===3?node.parentElement:node).closest('[data-tex-start]')
 if(tex){
  return start+liveOffset(tex)+Number(edge==='start'?tex.dataset.texStart:tex.dataset.texEnd)
 }
 // A display equation is one selectable unit, including both delimiters.
 // KaTeX glyphs (especially fractions) are not in TeX source order.
 if(el.matches('.katex-display')){
  return edge==='start'?start:end
 }
 const runs=textRuns(el)
 const run=runs.find(r=>r.node===node)
 if(run){
  if(includeSyntax&&!offset){
   const first=el.querySelector('[data-tex-start]')
   if(run===runs[0]&&(!first||Number(first.dataset.texStart)+start>=run.from))return start
   const item=node.parentElement.closest('li[data-marker]')
   const math=item?.querySelector('[data-tex-start]')
   if(item&&(!math||Number(math.dataset.texStart)+start>=run.from)&&runs.find(r=>item.contains(r.node))===run)return start+Number(item.dataset.marker)
  }
  if(includeSyntax&&run===runs.at(-1)&&offset===node.length){
   const math=Array.from(el.querySelectorAll('[data-tex-end]')).at(-1)
   if(!math||Number(math.dataset.texEnd)+start<=run.to)return end
  }
  return run.from+offset
 }
 const next=runs.find(r=>node.compareDocumentPosition(r.node)&Node.DOCUMENT_POSITION_FOLLOWING)
 return next?.from??(offset?end:start)
}
function anchorOffset(){
 const {box}=active
 return fieldStart()+(box.selectionDirection==='backward'?box.selectionEnd:box.selectionStart)
}
// WebKit's custom highlights paint text, but skip generated list markers.
const markedItems=new Set()
function clearMarkers(){
 for(const item of markedItems)item.classList.remove('selected-marker')
 markedItems.clear()
}
// Paint a single box around the typeset content instead of highlighting
// individual fraction bars, superscripts and the empty sides of a line.
const markedMath=new Set()
function highlightMath(formulas){
 const selected=new Set(formulas)
 for(const el of markedMath){
  if(selected.has(el))continue
  el.classList.remove('selected-math')
  el.style.removeProperty('--math-inset')
  markedMath.delete(el)
 }
 for(const el of formulas){
  if(markedMath.has(el))continue
  const row=el.querySelector('.katex-html')
  const first=row?.querySelector(':scope > .base')
  if(!first||!row.offsetWidth)continue
  el.style.setProperty('--math-inset',100*first.offsetLeft/row.offsetWidth+'%')
  el.classList.add('selected-math')
  markedMath.add(el)
 }
}
function clearHighlight(){
 highlightMath([])
 clearMarkers()
 CSS.highlights?.delete('note-selection')
}
function paintRange(from,to,blocks){
 if(!CSS.highlights)return
 const selected=Array.from(blocks).filter(el=>{
  const start=sourceStart(el)
  return start<to && start+(+el.dataset.to-Number(el.dataset.from))+liveOffset(el)>from
 })
 if(!selected.length){clearHighlight();return}
 // Give WebKit a single contiguous range, with text-node endpoints.
 const range=document.createRange()
 const first=selected[0],last=selected.at(-1)
 const markerAt=(block,pos)=>block.querySelector('li[data-marker="'+(pos-sourceStart(block))+'"]')
 const a=textRuns(first).find(run=>run.from<=from&&from<=run.to)
 const b=textRuns(last).find(run=>run.from<=to&&to<=run.to)
 const startMath=first.querySelector('[data-tex-start="'+(from-sourceStart(first))+'"]')
 const endMath=last.querySelector('[data-tex-end="'+(to-sourceStart(last))+'"]')
 if(a)range.setStart(a.node,from-a.from)
 else range.setStartBefore(markerAt(first,from)||startMath||first)
 if(b)range.setEnd(b.node,to-b.from)
 else if(markerAt(last,to))range.setEndBefore(markerAt(last,to))
 else range.setEndAfter(endMath||last)
 clearMarkers()
 for(const block of selected){
  const start=sourceStart(block)
  for(const item of block.querySelectorAll('li[data-marker]')){
   const pos=start+Number(item.dataset.marker)
   if(pos<from||pos>=to)continue
   item.classList.add('selected-marker')
   markedItems.add(item)
  }
 }
 const formulas=selected.filter(el=>el.matches('.katex-display'))
 highlightMath(formulas)
 CSS.highlights.set('note-selection',new Highlight(range))
}
// Keep the preview intact while the user selects across paragraphs. One
// native field owns the range, so typing, cut, paste and undo work together.
function revealRange(){
 const {box,span}=active
 if(!span)return
 clearHighlight()
 active.span=null
 box.classList.remove('range-owner')
 for(const el of span.blocks)el.remove()
 resize(current,true)
}
function setRange(anchor,head,preserve=false){
 if(composing||!current)return
 const from=Math.min(anchor,head),to=Math.max(anchor,head)
 const dir=head<anchor?'backward':'forward'
 if(active && (!preserve||active.span) && from>=fieldStart() && to<=draft.length-active.after.length){
  const {box}=active
  const base=fieldStart()
  box.focus({preventScroll:true})
  box.setSelectionRange(from-base,to-base,dir)
  if(active.span)paintRange(from,to,active.span.blocks)
  return
 }
 if(active)finishBlock(false)
 const all=[...paper.querySelectorAll(':scope > [data-from]')]
 const blocks=all.filter(el=>+el.dataset.to>=from && +el.dataset.from<=to)
 if(!blocks.length)return
 const start=Math.min(from,+blocks[0].dataset.from)
 const end=Math.max(to,+blocks.at(-1).dataset.to)
 if(!preserve && blocks.length===1 && !blocks[0].matches('.katex-display') && start===+blocks[0].dataset.from && end===+blocks[0].dataset.to){
  openBlock(blocks[0],from-start)
 }else{
  openBlock(null,from-start,true,{start,end,blocks})
 }
 active.box.setSelectionRange(from-start,to-start,dir)
 if(active.span)paintRange(from,to,blocks)
}
function selectDocument(){
 if(!current||composing)return
 setRange(0,draft.length)
}
function jumpDocument(bottom,extend){
 if(!active||composing)return
 const head=bottom?draft.length:0
 if(extend){
  let anchor=anchorOffset()
  // Include an otherwise empty heading prefix when deleting from its visible start.
  if(bottom){
   const line=draft.lastIndexOf('\n',anchor-1)+1
   if(/^ {0,3}#{1,6}[ \t]+$/.test(draft.slice(line,anchor)))anchor=line
  }
  setRange(anchor,head)
 }else {
  finishBlock(false)
  const blocks=paper.querySelectorAll(':scope > [data-from]')
  openBlock(bottom?blocks[blocks.length-1]:blocks[0],bottom?Infinity:0)
 }
 viewport.scrollTop=bottom?viewport.scrollHeight:0
}
document.addEventListener('selectionchange',()=>{
 if(composing||equationPress?.head)return
 const selection=getSelection()
 if(!selection.isCollapsed&&paper.contains(selection.anchorNode)&&paper.contains(selection.focusNode)){
  const range=selection.getRangeAt(0)
  highlightMath([...paper.querySelectorAll(':scope > .katex-display')].filter(el=>range.intersectsNode(el)))
  return
 }
 if(!active?.span){
  if(!extending)highlightMath([])
  return
 }
 const {box,before,span}=active
 if(box.selectionStart===box.selectionEnd){
  const pos=before.length+box.selectionStart
  const el=span.blocks.find(el=>+el.dataset.from<=pos&&+el.dataset.to>=pos)
  if(!el){revealRange();return}
  clearHighlight()
  active=null
  box.remove()
  openBlock(el,pos-Number(el.dataset.from))
 }
 else paintRange(before.length+box.selectionStart,before.length+box.selectionEnd,span.blocks)
})

let extending=null,selectedOnRelease=false,equationPress=null
// A native document selection cannot enter a textarea. During a drag
// starting outside it, expose the same raw text as a selectable DOM node.
function mirrorEditor(){
 const {box}=active
 // While dragging across a live paragraph, show the same list indentation,
 // line breaks and emphasis as the selection will have after mouse-up.
 if(!active.cell&&!active.preview){
  const fragment=document.createElement('template')
  fragment.innerHTML=renderBlocks(box.value)
  const block=fragment.content.firstElementChild
  if(block&&block.dataset.from==='0'&&Number(block.dataset.to)===box.value.length){
   block.dataset.from=fieldStart()
   block.dataset.to=fieldStart()+box.value.length
   active.mirror=block
   box.replaceWith(block)
   if(block.querySelector('.katex'))fitTypography(block)
   return
  }
 }
 const mirror=document.createElement('div')
 mirror.className=box.className
 mirror.style.cssText=box.style.cssText
 mirror.textContent=box.value
 active.mirror=mirror
 box.replaceWith(mirror)
}
function restoreEditor(){
 if(!active?.mirror)return
 active.mirror.replaceWith(active.box)
 active.mirror=null
}
window.addEventListener('blur',()=>{
 restoreEditor()
 if(extending||equationPress){extending=null;equationPress=null;clearHighlight()}
})
function endDrag(anchor,head){
 selectedOnRelease=true
 setRange(anchor,head,true)
}
function pointerOffset(e,anchor){
 const formula=e.target.closest('.katex-display[data-from]')
 if(formula)return sourcePoint(formula,0,true,anchor<sourceStart(formula)?'end':'start')
 const r=document.caretRangeFromPoint(e.clientX,e.clientY)
 if(!r)return null
 // WebKit snaps points in the gap before a formula to its first glyph.
 // A drag that never reaches the formula must not delete it.
 const node=r.startContainer
 const nearby=(node.nodeType===3?node.parentElement:node).closest('.katex-display[data-from]')
 if(nearby){
  const rect=nearby.getBoundingClientRect()
  if(e.clientY<rect.top&&nearby.previousElementSibling===active.box)return null
  if(e.clientY>rect.bottom&&nearby.nextElementSibling===active.box)return null
  return sourcePoint(nearby,0,true,e.clientY<rect.top?'start':'end')
 }
 return sourcePoint(node,r.startOffset,true)
}
document.addEventListener('mousedown',()=>{
 restoreEditor()
 selectedOnRelease=false
 equationPress=null
},true)
paper.addEventListener('mousedown',e=>{
 if(e.button!==0||composing)return
 const formula=e.target.closest('.katex-display[data-from]')
 if(formula&&!e.shiftKey)equationPress={formula,x:e.clientX,y:e.clientY,head:null}
 if(!active)return
 if(e.target===active.box){
  extending={box:active.box,anchor:null,head:null}
 }else if(e.shiftKey && e.target.closest('[data-from]')){
  const head=pointerOffset(e,anchorOffset())
  if(head===null)return
  e.preventDefault()
  setRange(anchorOffset(),head)
 }else if(!active.span&&!e.shiftKey)mirrorEditor()
})
document.addEventListener('mousemove',e=>{
 // In a fraction WebKit can resolve both endpoints to the same caret.
 // A drag inside that equation still selects it. A click edits the TeX.
 if(equationPress){
  const {formula,x,y}=equationPress
  const head=Math.hypot(e.clientX-x,e.clientY-y)>=3?e.target.closest('.katex-display[data-from]'):null
  if(equationPress.head!==head){
   equationPress.head=head
   if(!head)highlightMath([])
   else if(head===formula)highlightMath([formula])
   else{
    const a=sourceStart(formula),b=sourceStart(head)
    highlightMath([...paper.querySelectorAll(':scope > .katex-display[data-from]')].filter(el=>{
     const pos=sourceStart(el)
     return pos>=Math.min(a,b)&&pos<=Math.max(a,b)
    }))
   }
  }
 }
 if(!extending||extending.box!==active?.box)return
 // On macOS a backwards drag can report selectionDirection 'none'.
 // Preserve the original caret before WebKit extends its native selection.
 extending.anchor??=anchorOffset()
 const rect=active.box.getBoundingClientRect()
 if(e.clientY>=rect.top&&e.clientY<=rect.bottom){
  if(extending.head!==null)clearHighlight()
  extending.head=null
  return
 }
 const head=pointerOffset(e,extending.anchor)
 if(head===null){
  if(e.target===paper&&extending.head!==null){
   clearHighlight()
   extending.head=null
  }
  return
 }
 extending.head=head
 const anchor=extending.anchor
 paintRange(Math.min(anchor,head),Math.max(anchor,head),paper.querySelectorAll(':scope > [data-from]'))
})
document.addEventListener('mouseup',e=>{
 const drag=extending,press=equationPress
 extending=null
 equationPress=null
 if(e.button!==0||composing){restoreEditor();return}
 if(press?.head&&paper.contains(press.formula)&&paper.contains(press.head)){
  const forward=sourceStart(press.formula)<=sourceStart(press.head)
  const start=sourcePoint(press.formula,0,true,forward?'start':'end')
  const end=sourcePoint(press.head,0,true,forward?'end':'start')
  restoreEditor()
  getSelection().removeAllRanges()
  endDrag(start,end)
  return
 }
 if(drag?.box && drag.box===active?.box){
  if(drag.head!==null){
   // If dragging over an existing selection, the first mousemove can
   // still report its old caret. Trust the far edge selected on release.
   const {box}=active
   const start=fieldStart()
   const anchor=box.selectionStart===box.selectionEnd?drag.anchor:
    start+(drag.head<=start?box.selectionEnd:box.selectionStart)
   endDrag(anchor,drag.head)
  }
  // A drag released in the paper margin can fire a click on <main>.
  // Do not interpret that synthetic click as a request to finish editing.
  else if(drag.box.selectionStart!==drag.box.selectionEnd)selectedOnRelease=true
  return
 }
 const s=getSelection()
 const inside=!s.isCollapsed&&paper.contains(s.anchorNode)&&paper.contains(s.focusNode)
 const range=inside?s.getRangeAt(0):null
 const forward=range&&s.anchorNode===range.startContainer&&s.anchorOffset===range.startOffset
 const a=inside?sourcePoint(s.anchorNode,s.anchorOffset,true,forward?'start':'end'):null
 const b=inside?sourcePoint(s.focusNode,s.focusOffset,true,forward?'end':'start'):null
 restoreEditor()
 if(a===null||b===null||a===b)return
 s.removeAllRanges()
 endDrag(a,b)
})

paper.addEventListener('click',e=>{
 if(selectedOnRelease&&e.detail){e.preventDefault();return}
 if(e.target===active?.box||e.shiftKey||composing)return
 e.preventDefault()
 if(!active&&!getSelection().isCollapsed)return
 const node=e.target.closest('[data-from]')
 if(!node){if(active)finishBlock();else beginInline(current,17,0,0);return}
 const r=document.caretRangeFromPoint?.(e.clientX,e.clientY)
 const at=sourceStart(node)
 const cell=node.matches('table')&&e.target.closest('[data-cell-start]')
 const tex=e.target.closest('[data-tex-start]')
 let offset
 if(tex||node.matches('.katex-display')){
  const start=tex?Number(tex.dataset.texStart):0
  const end=tex?Number(tex.dataset.texEnd):+node.dataset.to-Number(node.dataset.from)
  const base=at+liveOffset(tex||node)
  const raw=draft.slice(base+start,base+end)
  // Type into the expression on the first keystroke, before the closing
  // delimiter even for a multiline display or an escaped bracket pair.
  const close=/(?:\${1,2}|\\{1,2}[\u200b\u2060\ufeff]*[\])])\s*$/.exec(raw)
  offset=start+raw.slice(0,close?.index).trimEnd().length
 }else if(r&&node.contains(r.startContainer)){
  const pos=sourcePoint(r.startContainer,r.startOffset)
  if(pos!==null)offset=pos-at
 }
 if(cell){
  const row=cell.parentElement.rowIndex,col=cell.cellIndex
  const delta=liveOffset(cell)
  const base=Number(cell.dataset.cellStart)
  offset=offset===undefined?Infinity:Math.max(0,offset-base-(tex?0:delta))
  if(active){
   const top=node.getBoundingClientRect().top
   finishBlock(false)
   const fresh=paper.querySelector('table[data-from="'+at+'"]')
   const dest=fresh?.rows[row]?.cells[col]
   if(!dest){sendEdit('done',draft);return}
   openBlock(fresh,offset,true,null,dest,!!tex)
   viewport.scrollTop+=fresh.getBoundingClientRect().top-top
  }else openBlock(node,offset,true,null,cell,!!tex)
  ensureCaretVisible()
  return
 }
 let target=node
 if(active){
  const top=node.getBoundingClientRect().top
  finishBlock(false)
  const nodes=[...paper.querySelectorAll(':scope > [data-from]')]
  target=nodes.find(n=>+n.dataset.from===at)||nodes.find(n=>+n.dataset.from<=at&&+n.dataset.to>=at)
  if(target)viewport.scrollTop+=target.getBoundingClientRect().top-top
 }
 openBlock(target,offset,true,null,null,!!tex)
})
viewport.addEventListener('click',e=>{if(e.target===viewport&&active&&!selectedOnRelease)finishBlock()})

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

 // Format each replacement as a single document-history command.
 function replace(from,to,text,a,b){
  if(typeof rememberEdit==='function')rememberEdit()
  box.setRangeText(text,from,to,'end')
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
