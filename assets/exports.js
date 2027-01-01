// Use the same off-screen layout as the copied image. Preview zoom, the
// checkerboard and selections never participate in the export geometry.
function noteExportPlan(kind,expectedWidth,mode){
 const bounds=output.getBoundingClientRect()
 const width=output.offsetWidth,height=output.offsetHeight
 if(!current||!height||width!==expectedWidth||!output.childElementCount||
    mode!==(output.classList.contains('clear')?2:output.classList.contains('dark')?1:0)||
    previous.replace(/\r\n?/g,'\n')!==draft)return []
 const plan=[[bounds.x,bounds.y,width,height],[0,height]]
 if(kind==='png')return plan
 const target=kind==='pdf'?11500:Math.min(3200,Math.max(1600,3.5*width))
 if(height<=target)return plan

 // Keep a heading with its following block. Prefer the gap between two
 // paragraphs, even if one large table or formula must exceed the target.
 const candidates=new Set()
 function gap(end,start){
  const y=Math.round((end+start)/2-bounds.top)
  if(y>0&&y<height&&end<=start+0.01)candidates.add(y)
 }
 function blocks(parent){
  let prev
  for(const child of parent.children){
   const rect=child.getBoundingClientRect()
   if(!rect.height)continue
   if(prev&&!prev.matches('h1,h2,h3,h4,h5,h6'))gap(prev.getBoundingClientRect().bottom,rect.top)
   if(rect.height>target){
    if(child.matches('ol,ul,blockquote'))blocks(child)
    else if(child.matches('pre,p,li'))lines(child)
    // Last resort for a single table beyond the file format limits:
    // never bisect a row, and keep the header with its first data row.
    else if(child.matches('table')&&rect.height>(kind==='pdf'?14000:37000)){
     for(const body of child.tBodies)blocks(body)
    }
   }
   prev=child
  }
 }
 function lines(block){
  // One very long code block or paragraph may have no block boundaries.
  // Measure actual painted lines, treating inline math and tables as atoms.
  const spans=[],range=document.createRange()
  function walk(node){
   if(node.nodeType===Node.TEXT_NODE){
    range.selectNodeContents(node)
    for(const r of range.getClientRects())if(r.height)spans.push(r)
   }else if(node.nodeType===Node.ELEMENT_NODE){
    if(node.matches('.katex,.katex-display,table'))spans.push(node.getBoundingClientRect())
    else for(const n of node.childNodes)walk(n)
   }
  }
  walk(block)
  spans.sort((a,b)=>a.top-b.top)
  let end
  for(const r of spans){
   if(end!==undefined&&end<r.top)gap(end,r.top)
   end=Math.max(end??r.bottom,r.bottom)
  }
 }
 blocks(output)
 const cuts=[0],options=[...candidates].sort((a,b)=>a-b)
 let i=0
 while(height-cuts.at(-1)>target){
  const start=cuts.at(-1),left=height-start
  // Balance the tail to avoid leaving a tiny final image.
  const desired=start+left/Math.ceil(left/target)
  while(i<options.length&&options[i]<=start)i++
  if(i===options.length)break
  while(i+1<options.length&&options[i+1]<=start+target&&
    Math.abs(options[i+1]-desired)<Math.abs(options[i]-desired))i++
  cuts.push(options[i++])
 }
 cuts.push(height)
 plan[1]=cuts
 return plan
}

// Leave text, editable content and the resize handles to their own gestures.
paper.addEventListener('mousemove',event=>{
 const box=paper.getBoundingClientRect()
 const scale=box.width/paper.offsetWidth
 const dx=Math.min(event.clientX-box.left,box.right-event.clientX)
 const dy=Math.min(event.clientY-box.top,box.bottom-event.clientY)
 const canDrag=!active&&dx>12&&!event.shiftKey&&!event.ctrlKey&&!event.metaKey&&
  (event.altKey||dx<36*scale||dy<30*scale)
 const cursor=canDrag?'grab':''
 if(paper.style.cursor!==cursor)paper.style.cursor=cursor
})
