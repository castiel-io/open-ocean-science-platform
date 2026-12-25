// The scientific model and exports keep their original values. Only translate
// text, accessible names and drawing labels at the presentation boundary.
const Locale=(()=>{
  const select=document.getElementById('language')
  const key='tethys.language', root=document.documentElement
  let choice='auto',english=false,source=new WeakMap()
  // A float cycle and a wave period share the same Chinese label.
  const byTopic={waves:{'周期':'Wave period'},hydro:{'时差':'Time offset'},tides:{'预报偏差':'Prediction error'}}
  let context
  const words=new Map(),first=new Map(),attrs=['title','aria-label','placeholder']
  const han=/[\u3400-\u9fff]/
  function add(entries){
    for(const [zh,en] of Object.entries(entries)){
      words.set(zh,en)
      if(!first.has(zh[0]))first.set(zh[0],[])
      first.get(zh[0]).push(zh)
    }
    for(const list of first.values())list.sort((a,b)=>b.length-a.length)
  }
  function translate(value){
    if(!english||typeof value!=='string'||!han.test(value))return value
    // Preserve local filenames even when a name contains a scientific term.
    const file=/[^\\/\s·|<>:*?"，。]+\.(?:nc4?|cdf|h5|hdf5|csv|tsv|txt|dat|json|shp|gz|bin|cache|html?)(?![\w.])/gi
    if(file.test(value))return value.split(new RegExp('('+file.source+')','gi'))
      .map((part,i)=>i%2?part:phrase(part)).join('')
    return phrase(value)
  }
  function phrase(value){
    const raw=value.trim()
    if(words.has(raw))return value.replace(raw,()=>context?.[raw]??words.get(raw))
    // Readouts, compound units and messages interpolate numbers and names.
    // Match full phrases first, keeping all digits, signs and precision.
    if(/^\d{4}\s*年$/.test(raw))return raw.slice(0,4)
    const text=value.replace(/^1 条剖面　整批复核/,'1 profile · Verified').replace(/第\s*(\d+)\s*个采样层的原始层号无效。/g,'Sample $1 has an invalid original level number.')
      .replace(/第\s*(\d+)\s*行/g,'Row $1. ')
      .replace(/· 第 (\d+) \/ (\d+) 层/g,'· Layer $1 / $2')
    let out='',i=0
    while(i<text.length){
      const part=first.get(text[i])?.find(k=>text.startsWith(k,i))
      if(!part){out+=text[i++];continue}
      const word=words.get(part)
      i+=part.length
      if(!word)continue
      if(/[\w.)%°]$/.test(out)&&/^[\w(]/.test(word))out+=' '
      out+=word
      if(/[\w.)%°]$/.test(word)&&/[\w(]/.test(text[i]||''))out+=' '
    }
    return out.replace(/。/g,'. ').replace(/[，、]/g,', ').replace(/：/g,': ')
      .replace(/[「」]/g,'"').replace(/（/g,' (').replace(/）/g,')')
      .replace(/　/g,'  ').replace(/ +([.,;)])/g,'$1').replace(/\.( +)$/g,'.')
  }

  // Remember the exact source on each live node. The panel, its event
  // handlers, selections and file inputs stay in place on a language change.
  function localize(node,attr){
    const original=attr?node.getAttribute(attr):node.data
    if(!original||node.parentElement?.matches('script,style')||!han.test(original))return
    if(node.parentElement?.closest('[translate=no],#cfName'))return
    const translated=translate(original)
    if(original===translated)return
    let saved=source.get(node)
    if(!saved)source.set(node,saved=new Map())
    saved.set(attr,[original,translated])
    if(attr)node.setAttribute(attr,translated)
    else node.data=translated
  }
  function visit(node){
    if(!english){
      source.get(node)?.forEach(([original,shown],attr)=>{
        if(attr){
          if(node.getAttribute(attr)===shown)node.setAttribute(attr,original)
        }else if(node.data===shown)node.data=original
      })
    }else if(node.nodeType===Node.TEXT_NODE)localize(node)
    else if(node.nodeType===Node.ELEMENT_NODE){
      for(const attr of attrs)if(node.hasAttribute(attr))localize(node,attr)
    }
  }
  function walk(node){
    if(node.nodeType===1&&node.matches('script,style,[translate=no]'))return
    visit(node)
    if(!node.firstChild)return
    const iter=document.createTreeWalker(node,NodeFilter.SHOW_TEXT|NodeFilter.SHOW_ELEMENT,{
      acceptNode:n=>n.nodeType===1&&n.matches('script,style,[translate=no]')?NodeFilter.FILTER_REJECT:NodeFilter.FILTER_ACCEPT
    })
    while(iter.nextNode())visit(iter.currentNode)
  }
  const observer=new MutationObserver(changes=>{
    for(const m of changes){
      if(m.type==='attributes')localize(m.target,m.attributeName)
      else if(m.type==='characterData')localize(m.target)
      else for(const child of m.addedNodes)if(child.isConnected)walk(child)
    }
  })
  function apply(){
    const preferred=navigator.languages?.[0]||navigator.language||'en'
    const useEnglish=choice==='auto'?!/^zh(?:-|$)/i.test(preferred):choice==='en'
    root.lang=useEnglish?'en':'zh-CN'
    select.value=choice
    if(english===useEnglish)return
    observer.disconnect()
    english=useEnglish
    walk(document.querySelector('title'))
    walk(document.body)
    if(english)observer.observe(document.body,{
      childList:true,characterData:true,subtree:true,attributeFilter:attrs
    })
    else source=new WeakMap()
    window.dispatchEvent(new Event('tethyslanguage'))
  }
  function start(initial){
    add(initial)
    try{
      const stored=localStorage.getItem(key)
      if(stored==='en'||stored==='zh-CN')choice=stored
    }catch{} // Some private windows and file URLs do not expose storage.
    select.onchange=()=>{
      choice=select.value
      try{
        if(choice==='auto')localStorage.removeItem(key)
        else localStorage.setItem(key,choice)
      }catch{}
      apply()
    }
    window.addEventListener('languagechange',()=>{if(choice==='auto')apply()})
    apply()
  }
  // Tooltips need their translated size before positioning at a chart edge.
  return {start,add,translate,setTopic(id){context=byTopic[id]},fitTip(node){if(english)walk(node)}}
})()
