// Local Markdown fence highlighter. Tokens retain their exact spelling, line
// endings and indentation; the only generated markup is a fixed set of spans.
;(()=>{
 const aliases={
  py:'python',python3:'python',js:'javascript',jsx:'javascript',ts:'javascript',
  typescript:'javascript',tsx:'javascript',mjs:'javascript',cjs:'javascript',
  bash:'shell',sh:'shell',zsh:'shell',console:'shell',rs:'rust',golang:'go',
  c:'cpp','c++':'cpp',h:'cpp',java:'cpp','c#':'cpp',cs:'cpp',csharp:'cpp',
  mysql:'sql',postgresql:'sql',sqlite:'sql',xml:'html',svg:'html',jsonc:'json'
 }
 const language={
  python:'and as assert async await break class continue def del elif else except finally for from global if import in is lambda match case nonlocal not or pass raise return try while with yield',
  javascript:'abstract as async await break case catch class const continue debugger declare default delete do else enum export extends finally for from function if implements import in instanceof interface let new of private protected public readonly return static super switch this throw try type typeof var void while yield',
  cpp:'abstract auto bool break case catch char class const constexpr continue default do double else enum extends final float for if import include int interface long namespace new override package private protected public return short signed sizeof static struct switch template this throw try typedef typename union unsigned using virtual void while',
  swift:'actor as async await break case catch class continue default defer do else enum extension fileprivate final for func guard if import in init inout internal is let mutating open override private protocol public repeat return self static struct super switch throws throw try typealias var weak where while',
  go:'break case chan const continue default defer else fallthrough for func go goto if import interface map package range return select struct switch type var',
  rust:'as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod move mut pub ref return self static struct super trait type unsafe use where while',
  shell:'alias case do done echo elif else esac exit export fi for function if in local printf return set then until while',
  sql:'add all alter and as asc avg between by case count create database default delete desc distinct drop else end exists from full group having in index inner insert into is join key left like limit max min not null on or order outer over partition primary right select set sum table then union unique update values when where with',
  json:'',html:'',css:''
 }
 const words=Object.fromEntries(Object.entries(language).map(([k,v])=>[k,new Set(v.split(' '))]))
 const escape=md.utils.escapeHtml
 const color=(name,text)=>'<span class="syn-'+name+'">'+escape(text)+'</span>'
 const literals=new Set('true false True False None null nil undefined NaN Infinity NULL nullptr'.split(' '))
 const tokens=/[A-Za-z_$][\w$]*|\b0[xX][\da-fA-F_]+|\b\d[\d_]*(?:\.\d+)?(?:[eE][+-]?\d+)?|[\s\S]/y
 function quoted(src,start,quote){
  for(let i=start+quote.length;i<src.length;i++){
   if(src.startsWith(quote,i))return i+quote.length
   if(src[i]==='\\')i++
   else if(src[i]==='\n'&&quote.length===1&&quote!=='`')return i
  }
  return src.length
 }
 function through(src,at,stop){
  const i=src.indexOf(stop,at)
  return i<0?src.length:i+stop.length
 }
 md.options.highlight=(src,hint)=>{
  const name=(hint||'').toLowerCase()
  const lang=Object.hasOwn(aliases,name)?aliases[name]:name
  if(!Object.hasOwn(words,lang)||src.length>200000)return ''
  const line=lang==='shell'||lang==='python'?'#':lang==='sql'?'--':lang==='html'||lang==='css'?null:'//'
  let html='',start=0,pos=0
  while(pos<src.length){
   const begin=pos
   let kind=''
   if(line&&src.startsWith(line,pos)){
    pos=through(src,pos+line.length,'\n');kind='comment'
   }else if(lang==='html'&&src.startsWith('<!--',pos)){
    pos=through(src,pos+4,'-->');kind='comment'
   }else if(line!=='#'&&src.startsWith('/*',pos)){
    pos=through(src,pos+2,'*/');kind='comment'
   }else if(src[pos]==='"'||src[pos]==="'"||src[pos]==='`'){
    const q=src[pos]
    const triple=(lang==='python'||lang==='swift')&&src.startsWith(q.repeat(3),pos)
    pos=quoted(src,pos,triple?q.repeat(3):q);kind='string'
   }else{
    tokens.lastIndex=pos
    const token=tokens.exec(src)[0]
    pos=tokens.lastIndex
    if(/^\d/.test(token)||literals.has(token))kind='literal'
    else if(words[lang].has(lang==='sql'?token.toLowerCase():token))kind='keyword'
    else if(/^[A-Za-z_$]/.test(token)){
     if(lang==='html'&&['<','/'].includes(src[begin-1]))kind='keyword'
     else if(src[pos]==='('||(lang==='css'&&src[pos]===':'))kind='call'
    }
   }
   if(kind){
    html+=escape(src.slice(start,begin))+color(kind,src.slice(begin,pos))
    start=pos
   }
  }
  return html+escape(src.slice(start))
 }
})()
