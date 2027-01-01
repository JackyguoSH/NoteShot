// A note has one undo stack, even though WebKit allocates a new field when
// changing paragraphs. Offsets here and in inline.js use UTF-16 source indices.
const edits={past:[],future:[],flags:'',owner:0}
function reportUndoState(){
 const flags=Number(!!edits.past.length)+''+Number(!!edits.future.length)
 if(flags!==edits.flags){
  edits.flags=flags
  sendEdit('undoState',flags)
 }
}
function resetEditHistory(){
 edits.past.length=edits.future.length=0
 reportUndoState()
}
function editSource(){
 const {before,after,box,fill=''}=active
 return before+(box.value?fill:'')+box.value+after
}
function fieldStart(){
 return active.before.length+(active.box.value?active.fill?.length||0:0)
}
function captureEdit(text=editSource()){
 const {box,cell,preview,display,span}=active
 const pos=fieldStart()
 return {text,start:pos+box.selectionStart,end:pos+box.selectionEnd,dir:box.selectionDirection,
         preserve:!!span,math:!!preview&&!display,
         scroll:viewport.scrollTop,cell:cell?[cell.parentElement.rowIndex,cell.cellIndex]:null}
}
function rememberEdit(){
 if(!composing)active.pending=captureEdit()
}
function saveEdit(text,type){
 const {past,future}=edits
 const before=active.pending||captureEdit(draft)
 const after=captureEdit(text)
 // WebKit may deliver an input without beforeinput for an accessibility or
 // programmatic replacement. Its new caret can be outside the old text.
 if(!active.pending){
  let from=0,left=draft.length,right=text.length
  while(from<left&&from<right&&draft[from]===text[from])from++
  while(left>from&&right>from&&draft[left-1]===text[right-1]){left--;right--}
  before.start=from
  before.end=left
 }
 const last=past.at(-1),time=performance.now()
 // Consecutive typing/deletion belongs to one command until the caret
 // moves, composition ends, a paste arrives or the user changes fields.
 if(type&&['insertText','deleteContentBackward','deleteContentForward'].includes(type)&&
    last?.owner===active.owner&&last.type===type&&time-last.time<850&&
    before.start===before.end&&last.after.end===before.start&&last.after.text===before.text){
  Object.assign(last,{after,time})
 }else{
  past.push({before,after,time,type,owner:active.owner})
 }
 future.length=0
 let chars=0
 for(let i=past.length-1;i>=0;i--){
  chars+=past[i].before.text.length+past[i].after.text.length
  if((chars>8000000||past.length-i>100)&&i<past.length-1){past.splice(0,i+1);break}
 }
 reportUndoState()
}
function stepEditHistory(redo){
 if(composing)return false
 const stack=redo?edits.future:edits.past
 const entry=stack.at(-1)
 if(!entry)return false
 const original=redo?entry.before:entry.after
 if(original.text!==draft){resetEditHistory();return false}
 const state=redo?entry.after:entry.before
 stack.pop()
 ;(redo?edits.past:edits.future).push(entry)
 const editing=!!active
 clearHighlight()
 extending=null
 active=null
 draft=state.text
 if(current)repaint()
 if(editing){
  const {start,end,dir}=state
  const block=[...paper.querySelectorAll(':scope > [data-from]')].find(n=>+n.dataset.from<=start&&+n.dataset.to>=end)
  const cell=state.cell&&block?.rows?.[state.cell[0]]?.cells[state.cell[1]]
  if(block&&(!state.preserve||start===end)){
   openBlock(block,0,true,null,cell,state.math)
   const base=fieldStart()
   active.box.setSelectionRange(start-base,end-base,dir)
  }else if(start!==end)setRange(dir==='backward'?end:start,dir==='backward'?start:end,state.preserve)
  else openBlock(null,start)
 }
 viewport.scrollTop=state.scroll
 sendEdit('change',draft)
 if(!editing)sendEdit('done',draft)
 reportUndoState()
 return true
}

// Row tokens carry exact line numbers. The individual table-cell tokens
// don't, so split on the same unescaped pipes as the Markdown parser.
function markTableCells(block,lines,starts){
 const base=starts[block[0].map[0]]
 let cells,index,missing
 for(const token of block){
  if(token.type==='tr_open'&&token.map){
   const line=token.map[0],raw=lines[line],offset=starts[line]-base
   let left=raw.length-raw.trimStart().length
   let right=raw.trimEnd().length
   if(raw[left]==='|')left++
   const trailing=raw[right-1]==='|'&&raw[right-2]!=='\\'
   if(trailing)right--
   cells=[]
   index=0
   for(let i=left;i<=right;i++){
    if(i<right&&(raw[i]!=='|'||raw[i-1]==='\\'))continue
    const part=raw.slice(left,i)
    const a=left+part.length-part.trimStart().length
    cells.push([offset+a,offset+a+part.trim().length])
    left=i+1
   }
   missing=offset+raw.slice(0,right).trimEnd().length
  }
  if(cells&&(token.type==='th_open'||token.type==='td_open')){
   const [from,to]=cells[index]||[missing,missing]
   token.attrSet('data-cell-start',from)
   token.attrSet('data-cell-end',to)
   if(index>=cells.length)token.attrSet('data-fill',index-cells.length+1)
   index++
  }
 }
}
function normalizeCell(box){
 const clean=value=>value.replace(/(?<!\\)\|/g,'\\|').replace(/\r?\n/g,' ')
 const value=clean(box.value)
 if(value===box.value)return
 const a=clean(box.value.slice(0,box.selectionStart)).length,b=clean(box.value.slice(0,box.selectionEnd)).length
 box.value=value
 box.setSelectionRange(a,b)
}
function nextCell(key,reverse,x=null){
 const {cell,box}=active
 const table=cell.closest('table')
 const row=cell.parentElement.rowIndex,col=cell.cellIndex
 const step=reverse?-1:1
 const across=key==='Tab'||key==='ArrowRight'||key==='ArrowLeft'
 const dest=across?[...table.querySelectorAll('th,td')][row*table.rows[0].cells.length+col+step]:
                  table.rows[row+step]?.cells[col]
 if(!dest){
  if(key==='Tab'||key==='Enter')finishBlock()
  else moveAcross(reverse,x)
  return
 }
 const ri=dest.parentElement.rowIndex,ci=dest.cellIndex
 const start=table.dataset.from,top=table.getBoundingClientRect().top
 const caret=box.selectionStart
 finishBlock(false)
 const fresh=paper.querySelector('table[data-from="'+start+'"]')
 const next=fresh?.rows[ri]?.cells[ci]
 if(!next){sendEdit('done',draft);return}
 openBlock(fresh,across?(reverse?Infinity:0):caret,true,null,next)
 if(key==='Tab'||key==='Enter')active.box.select()
 viewport.scrollTop+=fresh.getBoundingClientRect().top-top
 ensureCaretVisible()
}
function updateFormula(){
 if(!active.preview)return
 const node=active.preview
 const value=active.box.value.trim()
 if(node.raw===value)return
 node.raw=value
 if(active.display){
  const f=delimiters(value)
  const text=f?.display?value.slice(f.length).replace(/\$\$$|\\{1,2}[\u200b\u2060\ufeff]*\]$/,''):value
  node.innerHTML=f?.display?formulaBody(text,f):math(text,true)
 }else{
  // Inline equations remain in context, including mixed prose or table cells.
  node.innerHTML=md.renderInline(value)
 }
 if(typeof fitTypography==='function')fitTypography(node)
 else for(const row of node.querySelectorAll('.katex-html')){
  if(row.scrollWidth>node.clientWidth)row.style.zoom=node.clientWidth/row.scrollWidth
 }
}
function smartListBreak(){
 const {box,cell,display,code}=active
 if(cell||display||code)return false
 const value=box.value,a=box.selectionStart,b=box.selectionEnd
 const from=value.slice(0,a).lastIndexOf('\n')+1
 const end=value.indexOf('\n',b)
 const row=value.slice(from,end<0?undefined:end)
 const item=row.match(/^([ \t]*(?:>[ \t]*)*)([-+*]|\d{1,9}[.)])([ \t]+)(\[[ xX]\][ \t]+)?(.*)$/)
 if(!item)return false
 const [,indent,marker,space,task,body]=item
 if(a<from+indent.length+marker.length+space.length)return false
 const ordered=marker.length>1
 const next=ordered?(Number(marker.slice(0,-1))+1)+marker.slice(-1):marker
 rememberEdit()
 if(!body.trim()){
  // A single line break is still a lazy continuation in Markdown. Leave a
  // blank line so typing immediately after the empty item exits the list.
  const gap=from>0&&value[from-2]!=='\n'?'\n':''
  box.setRangeText(gap,from,end<0?value.length:end,'end')
 }else{
  const insert='\n'+indent+next+space+(task?'[ ] ':'')
  box.setRangeText(insert,a,b,'end')
  if(ordered&&end!==-1){
   // Continue only the immediately following list at this indentation.
   let pos=end+insert.length-(b-a)+1
   let count=parseInt(next,10)
   while(pos<box.value.length){
    let stop=box.value.indexOf('\n',pos)
    if(stop<0)stop=box.value.length
    const line=box.value.slice(pos,stop)
    const m=line.match(/^([ \t]*(?:>[ \t]*)*)(\d{1,9})([.)])[ \t]+/)
    if(!m||m[1]!==indent||m[3]!==marker.slice(-1))break
    const start=pos+indent.length,n=String(++count)
    box.setRangeText(n,start,start+m[2].length,'preserve')
    pos=stop+n.length-m[2].length+1
   }
  }
 }
 flushInput()
 return true
}

// Textareas do not expose a range rectangle. Lay out an unscaled text copy
// for one frame and project it through the preview's current transform.
function withCaretLayout(box,read){
 const r=box.getBoundingClientRect()
 if(!box.clientWidth||!r.width)return null
 const mirror=document.createElement('div'),css=getComputedStyle(box)
 mirror.style.cssText='position:fixed;left:0;top:0;opacity:0;pointer-events:none;user-select:none;margin:0'
 for(const name of ['fontFamily','fontSize','fontWeight','fontStyle','lineHeight','letterSpacing','textAlign','whiteSpace','wordBreak','lineBreak','overflowWrap','tabSize','direction','fontVariantNumeric','textIndent'])mirror.style[name]=css[name]
 mirror.style.width=css.width
 mirror.textContent=box.value+'\u200b'
 const range=document.createRange()
 const factor=r.width/parseFloat(css.width)
 const at=offset=>{
  range.setStart(mirror.firstChild,offset)
  range.collapse(true)
  const rect=range.getBoundingClientRect()
  return new DOMRect(r.x+(rect.left-box.scrollLeft)*factor,r.y+(rect.top-box.scrollTop)*factor,
                     1,(rect.height||parseFloat(css.lineHeight))*factor)
 }
 document.body.append(mirror)
 try{return read(at)}finally{mirror.remove()}
}
function editorCaretRect(){
 if(!active||active.span||active.mirror)return null
 const {box}=active
 return withCaretLayout(box,at=>at(box.selectionDirection==='backward'?box.selectionStart:box.selectionEnd))
}
function ensureCaretVisible(){
 const r=editorCaretRect()
 if(!r)return
 if(r.bottom>innerHeight-90)viewport.scrollTop+=r.bottom-innerHeight+90
 else if(r.top<48)viewport.scrollTop+=r.top-48
}
function visualEdge(backwards){
 const {box}=active
 return withCaretLayout(box,at=>{
  const caret=at(box.selectionStart)
  const edge=at(backwards?0:box.value.length)
  return Math.abs(edge.y-caret.y)<2?caret.x:null
 })
}
function offsetOnEdge(box,last,x){
 return withCaretLayout(box,at=>{
  const y=at(last?box.value.length:0).y
  let lo=0,hi=box.value.length
  while(lo<hi){
   const mid=(lo+hi)>>1,r=at(mid)
   if(r.y<y-2||(Math.abs(r.y-y)<2&&r.x<x))lo=mid+1
   else hi=mid
  }
  if(lo>0){
   const left=at(lo-1),right=at(lo)
   if(Math.abs(left.y-y)<2&&(right.y>y+2||Math.abs(x-left.x)<Math.abs(x-right.x)))lo--
  }
  if(lo<box.value.length&&Intl.Segmenter){
   lo=new Intl.Segmenter().segment(box.value).containing(lo).index
  }
  return lo
 })
}
function moveAcross(backwards,x=null){
 const {cell,before,after}=active
 const table=cell?.closest('table')
 const start=table?+table.dataset.from:before.length
 const end=table?+table.dataset.to+draft.length-active.originalLength:draft.length-after.length
 if(!(backwards?draft.slice(0,start):draft.slice(end)).trim())return false
 const y=viewport.scrollTop
 finishBlock(false)
 const blocks=[...paper.querySelectorAll(':scope > [data-from]')]
 const target=backwards?blocks.filter(n=>+n.dataset.to<=start).at(-1):blocks.find(n=>+n.dataset.from>=end)
 const next=target||blocks.find(n=>+n.dataset.from<=start&&+n.dataset.to>=start)
 const field=next?.matches('table')?Array.from(next.querySelectorAll('th,td')).at(backwards?-1:0):null
 const pos=target?(backwards?Infinity:0):start-(next?+next.dataset.from:0)
 openBlock(next,pos,true,null,field)
 viewport.scrollTop=y
 if(x!==null){
  const caret=offsetOnEdge(active.box,backwards,x)
  if(caret!==null)active.box.setSelectionRange(caret,caret)
 }
 ensureCaretVisible()
 return true
}
function handleEditorKey(e){
 if(e.altKey||e.ctrlKey||e.metaKey)return false
 const {box,cell}=active
 if(cell&&(e.key==='Tab'||e.key==='Enter')){
  nextCell(e.key,e.shiftKey)
  return true
 }
 if(e.shiftKey)return false
 if(e.key==='Enter')return smartListBreak()
 if(box.selectionStart!==box.selectionEnd)return false
 const left=box.selectionStart===0,right=box.selectionEnd===box.value.length
 if(cell&&((left&&e.key==='Backspace')||(right&&e.key==='Delete')))return true
 const vertical=e.key==='ArrowUp'||e.key==='ArrowDown'
 const backward=e.key==='ArrowLeft'||e.key==='ArrowUp'
 if(!vertical&&!(left&&e.key==='ArrowLeft'||right&&e.key==='ArrowRight'))return false
 const x=vertical?visualEdge(backward):null
 if(vertical&&x===null)return false
 if(cell){
  nextCell(e.key,backward,x)
  return true
 }
 return moveAcross(backward,x)
}

// Preserve raw source locations for math whose rendered glyph order differs
// from TeX, e.g. a fraction, a root, or a repeated symbol in the next cell.
function markInlineMath(block,source){
 let cursor=0,cell=false
 for(const token of block){
  if(token.type==='td_open'||token.type==='th_open'){
   cell=token.attrGet('data-cell-start')!==null
   if(cell)cursor=Number(token.attrGet('data-cell-start'))
  }
  if(!token.children?.some(child=>child.meta?.tex))continue
  for(const child of token.children){
   const raw=child.meta?.tex
   if(!raw){
    // An identical formula in a preceding code span is literal text.
    if(child.type==='code_inline'||child.type==='text'&&/[$\\]/.test(child.content)){
     const pos=source.indexOf(child.content,cursor)
     if(pos>=0)cursor=pos+child.content.length
    }
    continue
   }
   // Markdown tables unescape pipe separators before tokenizing the cell.
   const literal=cell?raw.replace(/\|/g,'\\|'):raw
   const from=source.indexOf(literal,cursor)
   if(from<0)continue
   cursor=from+literal.length
   child.content=child.content.replace(/^<span /,'<span data-tex-start="'+from+'" data-tex-end="'+cursor+'" ')
  }
 }
}
