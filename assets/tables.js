function numeric(value){
 return /^[+−-]?(?:\d[\d,]*\.?\d*|\.\d+)(?:[eE][+-]?\d+)?%?$/.test(value.replace(/\*\*|[^\S\n]/g,''))
}
function pipeTable(rows){
 const row=cells=>'| '+cells.map(x=>x.trim().replace(/\s*\n\s*/g,' ').replace(/(?<!\\)\|/g,'\\|')).join(' | ')+' |'
 const align=rows[0].map((_,i)=>rows.slice(1).every(r=>numeric(r[i]))?'---:':'---')
 return '\n\n'+[row(rows[0]),row(align),...rows.slice(1).map(row)].join('\n')+'\n\n'
}
function richTableSource(html){
 // Only read inert nodes. Never insert clipboard markup into the live page.
 const t=document.createElement('template')
 t.innerHTML=html
 const root=t.content
 if(!root.querySelector('table'))return ''
 const children=n=>Array.from(n.childNodes,walk).join('')
 function walk(n){
  if(n.nodeType===3)return n.data.replace(/\s+/g,' ')
  if(n.nodeType!==1||n.hidden||n.matches('script,style,button,svg,iframe,object,noscript'))return ''
  const tag=n.localName
  if(tag==='table'){
   const rows=Array.from(n.rows,r=>Array.from(r.cells,c=>children(c).trim()))
   if(rows.length<2||rows[0].length<2||rows.some(r=>r.length!==rows[0].length))throw Error('irregular')
   return pipeTable(rows)
  }
  if(tag==='br')return n.closest('td,th')?'<br>':'\n'
  if(tag==='pre')return '\n\n~~~\n'+n.textContent+'\n~~~\n\n'
  if(tag==='code')return String.fromCharCode(96)+n.textContent+String.fromCharCode(96)
  if(n.matches('.katex,.katex-display')){
   const tex=n.querySelector('annotation')?.textContent
   if(tex){const mark=n.matches('.katex-display')?'$$':'$';return mark+tex+mark}
  }
  const s=children(n)
  if(!s.trim())return s
  if(tag==='strong'||tag==='b'||/^(bold|[6-9]00)$/.test(n.style.fontWeight))return '**'+s.trim()+'**'
  if(tag==='em'||tag==='i')return '*'+s.trim()+'*'
  if(/^h[1-6]$/.test(tag))return '\n\n'+'#'.repeat(+tag[1])+' '+s.trim()+'\n\n'
  if(tag==='li')return '\n- '+s.trim()
  if(tag==='p'||tag==='div'||tag==='section')return '\n\n'+s.trim()+'\n\n'
  return s
 }
 return children(root).trim().replace(/\n[ \t]*\n(?:[ \t]*\n)+/g,'\n\n')
}
function restoreTables(src,html){
 if(html&&!/^\s*\|?\s*:?-{2,}:?\s*\|/m.test(src)){
  try{const rich=richTableSource(html);if(rich)return rich}catch{}
 }
 const lines=src.replace(/\r\n?/g,'\n').split('\n'),out=[]
 let fence=''
 for(let i=0;i<lines.length;i++){
  const s=lines[i],mark=s.match(/^ {0,3}(\x60{3,}|~{3,})/)
  if(mark||fence){
   if(mark)fence=fence?(mark[1].startsWith(fence)?'':fence):mark[1]
   out.push(s);continue
  }
  if(/^(?: {4}|\t)|\|/.test(s)){out.push(s);continue}
  const title=s.trim().replace(/\u00a0/g,' ')
  const split=x=>x.trim().split(/\t/).map(v=>v.trim())
  const head=title.includes('\t')?split(title):null
  const caption=title.match(/^(.{1,24}?)\s+(.{1,45}?[↑↓])$/)||title.match(/^(模型|名称|方法|项目|Model|Method)\s+(.{1,35})$/i)
  if(!head&&!caption){out.push(s);continue}
  let rows=[head||caption.slice(1)],j=i+1
  for(;j<lines.length;j++){
   const v=lines[j].trim()
   if(!v||v.includes('|'))break
   const cells=head?split(v):v.match(/^(.+?)\s+(\S+)$/)?.slice(1)
   if(!cells||cells.length!==rows[0].length||(!head&&!numeric(cells[1])))break
   rows.push(cells)
  }
  if(rows.length>=(head?2:3)){out.push(pipeTable(rows));i=j-1}
  else out.push(s)
 }
 return out.join('\n')
}
function alignTables(root){
 for(const table of root.querySelectorAll('table')){
  const [header,...rows]=table.rows
  if(!rows.length)continue
  Array.from(header.cells).forEach((cell,i)=>{
   if(rows.every(row=> !row.cells[i]?.querySelector('br')&&numeric(row.cells[i]?.textContent||''))){
    for(const r of table.rows){
     const c=r.cells[i]
     if(!c.style.textAlign)c.style.textAlign='right'
     c.style.fontVariantNumeric='tabular-nums'
    }
   }
  })
 }
}
