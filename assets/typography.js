// Run once on imported notes. Never rewrite a live draft or its selection offsets.
function normalizeNoteSource(source){
 const src=source.replace(/\r\n?/g,'\n').replace(/^\ufeff/,'')
 if(!/[\u200b\u2060\ufeff]|\n[ \t]*\n[ \t]*\n|\\\\[[(]/.test(src))return src
 const offsets=[0],tokens=[]
 for(const match of src.matchAll(/\n/g))offsets.push(match.index+1)
 offsets.push(src.length+1)
 // Let Markdown recognize nested fences and indented code, including blank lines.
 md.block.parse(src,md,{},tokens)
 function clean(text){
  return text.replace(invisible,'')
   .replace(/\n[ \t]*\n(?:[ \t]*\n)+/g,'\n\n')
   // Decode one extra escaping layer only on a balanced math pair.
   .replace(/(?<!\\)\\\\(?:\[([\s\S]*?)\\\\\]|\(([\s\S]*?)\\\\\))/g,(all,block,inline)=>{
    const body=(block??inline).replace(/\\\\\\\\|\\\\(?=[a-zA-Z{},!;:%#_$])/g,slashes=>slashes.slice(slashes.length/2))
    return block!==undefined?'\\['+body+'\\]':'\\('+body+'\\)'
   })
 }
 function prose(text){
  let end=0,result=''
  for(const match of text.matchAll(/(?<!`)(`+)(?!`)[\s\S]*?(?<!`)\1(?!`)/g)){
   result+=clean(text.slice(end,match.index))+match[0]
   end=match.index+match[0].length
  }
  return result+clean(text.slice(end))
 }
 let next=0
 const parts=[]
 for(const token of tokens){
  if(!token.map||!['fence','code_block'].includes(token.type))continue
  // Keep both separators in the prose so a fence does not add a third
  // newline when surrounded by extra blank lines.
  const from=offsets[token.map[0]],to=offsets[token.map[1]]-1
  if(next<from)parts.push(prose(src.slice(next,from)))
  parts.push(src.slice(from,to))
  next=to
 }
 return parts.join('')+prose(src.slice(next))
}

// Compute in logical CSS pixels so zooming the preview never changes the PNG.
function noteContentWidth(element){
 const style=getComputedStyle(element)
 return Math.max(1,element.clientWidth-parseFloat(style.paddingLeft)-parseFloat(style.paddingRight))
}
function fitNoteTables(tables){
 // Measure real glyphs, bold headers, inline code and math with WebKit's
 // intrinsic table layout. Apply all writes before reading the next pass.
 for(const table of tables){
  for(const key of ['table-layout','--cell-pad','zoom','font-size'])table.style.removeProperty(key)
  table.style.width='max-content'
  for(const th of table.rows[0].cells)th.style.removeProperty('width')
 }
 const layouts=tables.map(table=>{
  const width=noteContentWidth(table.parentElement)
  const em=parseFloat(getComputedStyle(table).fontSize)
  const widths=Array.from(table.rows[0].cells,cell=>cell.offsetWidth+2)
  const count=widths.length
  const ideal=widths.reduce((sum,w)=>sum+Math.min(w,em*14),0)
  // Reserve a readable label column and keep short numeric values intact.
  const min=widths.map((w,i)=>{
   const numeric=table.rows[1]?.cells[i]?.style.fontVariantNumeric==='tabular-nums'
   return Math.min(w,em*(numeric?8:i===0?6:4))
  })
  const total=min.reduce((a,b)=>a+b,0)
  const natural=widths.reduce((sum,w)=>sum+w,0)
  const room=Math.max(0,width-total)
  // When everything fits, share surplus space among *all* columns.
  const assigned=natural<=width ? widths.map(w=>w+(width-natural)/count):
   min.map((w,i)=>w+room*(widths[i]-w)/(natural-total||1))
  const budget=width/count/em
  return {table,ideal,assigned,budget,total:Math.max(width,total)}
 })
 for(const {table,ideal,assigned,budget,total} of layouts){
  table.style.removeProperty('width')
  table.style.tableLayout='fixed'
  table.dataset.naturalWidth=Math.ceil(ideal)
  if(budget<7)table.style.setProperty('--cell-pad','4px')
  if(budget<4.5)table.style.fontSize='.83em'
  if(budget<3)table.style.zoom=String(budget/3)
  assigned.forEach((w,i)=>table.rows[0].cells[i].style.width=(w*100/total)+'%')
 }
}
// Balance equation lines while favouring top-level relations and avoiding
// breaks within ordinary parentheses. Large chunks are handled separately.
function equationBreaks(chunks,widths,available){
 const breaks=[]
 let depth=0
 const costs=chunks.map(chunk=>{
  let relation=false
  for(const token of chunk.children){
   if(token.classList.contains('mopen'))depth++
   if(token.classList.contains('mclose'))depth=Math.max(0,depth-1)
   if(token.classList.contains('mrel'))relation=true
  }
  return depth?1:relation?-.08:0
 })
 let remaining=widths.reduce((a,b)=>a+b,0),start=0
 while(remaining>available+.01 && start<widths.length-1){
  const target=remaining/Math.ceil(remaining/available)
  let used=0,best=Infinity,next=start+1,cut=widths[start]
  for(let i=start;i<widths.length-1;i++){
   used+=widths[i]
   if(used>available+.01)break
   const cost=Math.abs(used-target)/available+costs[i]
   if(cost<best){best=cost;next=i+1;cut=used}
  }
  breaks.push(chunks[next])
  start=next
  remaining-=cut
 }
 return breaks
}
function fitTypography(root){
 if(!root?.offsetWidth)return
 const formulas=[...root.querySelectorAll('.katex-html')]
 for(const row of formulas){
  row.style.removeProperty('zoom')
  row.style.removeProperty('--wrap-inset')
  row.style.removeProperty('white-space')
  row.querySelectorAll(':scope > .note-break').forEach(br=>br.remove())
 }
 const tables=[...root.querySelectorAll('table')].filter(t=>t.rows[0]?.cells.length)
 fitNoteTables(tables)
 // KaTeX already groups unbreakable expressions into .base spans. Break
 // only between them, never inside fractions, matrices or paired delimiters.
 const plans=[]
 for(const row of formulas){
  const display=row.closest('.katex-display')
  const holder=display||row.closest('td,th,p,li,blockquote,h1,h2,h3,h4,h5,h6')||root
  const width=noteContentWidth(holder)-3
  if(width<12)continue
  const chunks=Array.from(row.children).filter(el=>el.classList.contains('base'))
  if(!chunks.length)continue
  const widths=chunks.map(el=>el.offsetWidth)
  const full=widths.reduce((a,b)=>a+b,0)
  const fixed=row.querySelector(':scope > .tag,:scope > .newline')
  const max=widths.reduce((a,b)=>Math.max(a,b),0)
  const limit=display&&fixed?full:max
  const zoom=Math.min(1,width/Math.max(1,limit))
  const breaks=display&&!fixed&&full*zoom>width?equationBreaks(chunks,widths,width/zoom):[]
  // Keep short inline expressions together, such as P(Y > 4).
  plans.push({row,full,zoom,breaks,chunks,nowrap:!display&&full<=width})
 }
 for(const {row,full,zoom,breaks,nowrap} of plans){
  if(nowrap)row.style.whiteSpace='nowrap'
  row.dataset.naturalWidth=full
  if(zoom<1)row.style.zoom=String(zoom)
  for(const chunk of breaks){
   const br=document.createElement('span')
   br.className='newline note-break'
   chunk.before(br)
  }
 }
 for(const {row,breaks,chunks} of plans){
  if(!breaks.length)continue
  const left=chunks.reduce((min,c)=>Math.min(min,c.offsetLeft),row.offsetWidth)
  row.style.setProperty('--wrap-inset',Math.max(0,left)*100/row.offsetWidth+'%')
 }
}

// Recommend a reproducible export width, independent of the current preview.
function recommendedWidth(paperSource=output){
 const size=parseFloat(getComputedStyle(paperSource).fontSize)||17
 const horizontal=80
 let need=size*25+horizontal
 for(const table of paperSource.querySelectorAll('table')){
  need=Math.max(need,Number(table.dataset.naturalWidth||0)+horizontal)
 }
 for(const row of paperSource.querySelectorAll('.katex-display .katex-html')){
  need=Math.max(need,Number(row.dataset.naturalWidth||0)+horizontal+12)
 }
 const ctx=document.createElement('canvas').getContext('2d')
 for(const code of paperSource.querySelectorAll('pre code')){
  const style=getComputedStyle(code)
  ctx.font=style.fontSize+' '+style.fontFamily
  for(const line of code.textContent.split('\n')){
   need=Math.max(need,ctx.measureText(line.replace(/\t/g,'    ')).width+horizontal+36)
  }
 }
 if(paperSource.textContent.length>2400)need=Math.max(need,720)
 return [540,720,960,1200,1440].find(w=>w>=need)||1440
}
