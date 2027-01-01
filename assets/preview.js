// Zoom is applied only to the paper in the scroll view. PDF/PNG use the
// unscaled off-screen output, whose position and width never follow gestures.
function resetReadingPosition(){
 previewScale=1
 viewport.scrollTo(0,0)
}
function zoomPreview(factor,x=innerWidth/2,y=innerHeight/2){
 if(!current||drag)return
 const before=page.getBoundingClientRect()
 const u=Math.min(1,Math.max(0,(x-before.left)/before.width))
 const v=Math.min(1,Math.max(0,(y-before.top)/before.height))
 const fit=visible(current)
 if(factor===0)previewScale=1
 else if(factor===-1){
  const target=(viewport.clientWidth-32)*current/(fit*(current-80))
  previewScale=previewScale>1.02?1:Math.max(1.2,target)
 }else previewScale*=factor
 previewScale=Math.min(Math.max(4,2*current/fit),Math.max(0.5,previewScale))
 if(Math.abs(previewScale-1)<0.0001)previewScale=1
 resize(current)
 const after=page.getBoundingClientRect()
 viewport.scrollBy(after.left+after.width*u-x,after.top+after.height*v-y)
 reportFrame()
 return Math.round(previewScale*100)
}
// Read the latest edit even within the delayed export window.
function suggestNoteWidth(){
 if(!active||draft===previous)return recommendedWidth()
 const probe=output.cloneNode(false)
 probe.innerHTML=renderBlocks(draft)
 document.body.append(probe)
 try{
  alignTables(probe)
  fitTypography(probe)
  return recommendedWidth(probe)
 }finally{probe.remove()}
}
// Keep the insertion point in view when typing in a horizontally zoomed note.
let caretFrame=0
function followHorizontalCaret(){
 if(caretFrame||!active||viewport.scrollWidth<=viewport.clientWidth)return
 caretFrame=requestAnimationFrame(()=>{
  caretFrame=0
  const rect=editorCaretRect()
  if(!rect)return
  if(rect.left<18)viewport.scrollLeft+=rect.left-18
  else if(rect.right>innerWidth-18)viewport.scrollLeft+=rect.right-innerWidth+18
 })
}
for(const name of ['input','keyup'])document.addEventListener(name,followHorizontalCaret,true)
