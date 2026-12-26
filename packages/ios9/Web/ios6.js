(function(){
 var outbox=[];
 window.oc9Take=function(){
   var next=JSON.stringify(outbox);outbox=[];return next;
 };
 window.webkit=window.webkit||{};
 window.webkit.messageHandlers={studio:{postMessage:function(payload){
   outbox.push(payload);
   if(outbox.length===1) setTimeout(function(){window.location.href='oc9bridge://flush';},0);
 }}};
 window.onerror=function(message,src,line){
   var f=document.getElementById('toast');
   f.className='';
   f.textContent='Ошибка интерфейса ('+line+'): '+message;
 };
 // The original WebKit can lose focus when UIKit shrinks a nested scroll area.
 // Keep the touched field in the visible pane while the software keyboard is up.
 var current;
 function edit(event){
   var field=event.target,pane=document.getElementById('sheetBody');
   if(!field||field.tagName!=='INPUT'||!pane||!pane.contains(field))return;
   if(current){
     current.classList.remove('typing');
     if(current.parentNode&&current.parentNode.classList)current.parentNode.classList.remove('typing');
   }
   current=field;
   pane.classList.add('typing');
   field.classList.add('typing');
   field.parentNode.classList.add('typing');
 }
 function place(){
   var pane=document.getElementById('sheetBody');
   if(!current||!pane||!pane.contains(current))return;
   if(window.innerHeight<266)pane.scrollTop=0;
   else if(document.activeElement===current){
     var pos=current.getBoundingClientRect(),box=pane.getBoundingClientRect();
     if(pos.top<box.top||pos.bottom>box.bottom)pane.scrollTop+=pos.top-box.top-10;
   }
 }
 document.addEventListener('focus',edit,true);
 // The synthesized click can land on a different button after the software
 // keyboard moves the page. Consume just the initial tap, leaving native
 // selection, scrolling and edits on an already focused field alone.
 var tap;
 document.addEventListener('touchstart',function(e){
   var field=e.target;
   tap=field!==document.activeElement&&/^(INPUT|TEXTAREA)$/.test(field.tagName)?field:null;
 },true);
 document.addEventListener('touchmove',function(){tap=null;},true);
 document.addEventListener('touchend',function(e){
   var field=tap;tap=null;
   if(!field||field!==e.target||field.readOnly||field.disabled)return;
   e.preventDefault();
   edit(e);
   setTimeout(function(){field.focus();place();},0);
 },true);
 window.addEventListener('resize',function(){setTimeout(place,0);setTimeout(place,320);},false);
 var flags=document.createElement('span').classList;
 if(!flags)return;
 flags.toggle('t',false);
 if(flags.contains('t')){
   var proto=Object.getPrototypeOf(flags);
   var old=proto.toggle;
   proto.toggle=function(name,value){
     if(arguments.length<2)return old.call(this,name);
     if(value)this.add(name);else this.remove(name);
     return !!value;
   };
 }
})();
