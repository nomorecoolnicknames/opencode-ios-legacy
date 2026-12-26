(function(){
"use strict";
var by=function(id){return document.getElementById(id);};
var icons={
  left:"M15 5l-7 7 7 7",add:"M12 5v14M5 12h14",close:"M6 6l12 12M18 6L6 18",
  hammer:"M3 18l9-9 3 3-9 9H3z M9 6l4-4 9 9-4 4z M14 3l2-1 5 5-1 2",
  play:"M6 4l14 8-14 8z",chevron:"M6 9l6 6 6-6",dots:"M5 12h.2M12 12h.2M19 12h.2",
  sliders:"M4 7h6m4 0h6M4 17h10m4 0h2M10 5h4v4h-4zM14 15h4v4h-4z",
  folder:"M3 5h7l2 2h9v12H3z",undo:"M9 5L4 10l5 5M4 10h10a5 5 0 010 10h-3",
  terminal:"M4 6l6 6-6 6m8 0h8","export":"M12 15V2m-5 5 5-5 5 5M5 11H3v10h18V11h-2",
  arrow:"M12 20V4m-7 7 7-7 7 7",tablet:"M6 2h12a2 2 0 012 2v16a2 2 0 01-2 2H6a2 2 0 01-2-2V4a2 2 0 012-2z M11 18h2",
  chat:"M3 4h18v13H9l-5 4v-4H3z",stop:"M6 6h12v12H6z",file:"M5 2h9l5 5v15H5zM14 2v6h5M9 13h6M9 17h4",
  check:"M4 12l5 5 11-11",plan:"M7 3h10v3h3v15H4V6h3zM7 3v5h10V3M8 13h8M8 17h5",
  paperclip:"M7 13l7-7a3 3 0 114 4l-9 9a5 5 0 01-7-7l10-10"
};
var verbs={read:"Чтение",list:"Список файлов",grep:"Поиск",edit:"Правка",write:"Запись",build:"Сборка",run:"Запуск"};
var pending={},drafts={},seq=0,state,config={},catalog=[],caps={},busy=false,plan=false,approval="",timer;
var chat=by("chat"),feed=by("feed"),prompt=by("prompt"),live=null,steps=null,lastBuild=null;
function icon(name){
  return '<svg viewBox="0 0 24 24" fill="'+(name==="stop"?"currentColor":"none")+'" stroke="currentColor" stroke-width="'+(name==="dots"?3.1:1.75)+'" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="'+icons[name]+'"/></svg>';
}
var i, all=document.querySelectorAll("[data-icon]");
for(i=0;i<all.length;i++)all[i].innerHTML=icon(all[i].getAttribute("data-icon"));
function show(id,visible){by(id).classList.toggle("hide",!visible);}
function text(id,s){by(id).textContent=s;}
function el(tag,cls,s,parent){
  var e=document.createElement(tag);e.className=cls||"";
  if(s!==null&&s!==undefined)e.textContent=s;
  if(parent)parent.appendChild(e);return e;
}
function click(id,fn){by(id).onclick=fn;}
function notify(s){
  text("toast",s);show("toast",true);clearTimeout(timer);timer=setTimeout(function(){show("toast",false);},3200);
}
function bridge(action,data,callback){
  var rid=++seq;
  pending[rid]=function(r){
    if(r.error){notify(r.error);if(action==="prompt"||action==="build"||action==="run")setBusy(false);return;}
    if(callback)callback(r);
  };
  window.webkit.messageHandlers.studio.postMessage({rid:rid,action:action,data:data||{}});
}
function reply(packet){
  var cb=pending[packet.rid];delete pending[packet.rid];
  if(cb)cb(packet.data);
}
window.deliver=function(packet){
  if(packet.rid)reply(packet);
  else if(packet.event)eventReceived(packet.event);
  else if(packet.done){
    var d=packet.done;
    if(approval){approval="";hideSheet();}
    setBusy(false);loadState(d.state);
    if(d.result.success===false&&lastBuild)showBuild();
  }
};
function setBusy(next){
  busy=next;prompt.readOnly=busy;
  ["plusTask","mode","model","actions","navBtn","heading","options"].forEach(function(id){by(id).disabled=busy;});
  by("send").innerHTML=icon(busy?"stop":"arrow");
  by("send").classList.toggle("stop",busy);
  by("send").setAttribute("aria-label",busy?"Остановить":"Отправить");
  show("progress",busy);text("activity",busy?"Подключение…":"");sizePrompt();
}
function row(parent,ico,title,on,action){
  var btn=el("button","row"+(on?" on":""),null,parent);
  el("i","",null,btn).innerHTML=icon(ico);el("span","",title,btn);btn.onclick=action;return btn;
}
function drawer(open){show("shade",open);show("drawer",open);}
click("navBtn",function(){drawer(true);});
by("shade").onclick=by("closeNav").onclick=function(){drawer(false);};
function button(label,fn,primary){
  var b=el("button",primary?"primary":"",label,by("sheetBtns"));b.onclick=fn;return b;
}
function sheet(title,wide){
  drawer(false);text("sheetTitle",title);by("sheet").classList.toggle("wide",!!wide);
  by("sheetBody").classList.remove("typing");by("sheetBody").innerHTML="";by("sheetBtns").innerHTML="";
  show("veil",true);show("close",!approval);by("sheetBody").scrollTop=0;
  return by("sheetBody");
}
function hideSheet(){if(!approval)show("veil",false);}
click("close",hideSheet);
by("veil").onclick=function(e){if(e.target===by("veil"))hideSheet();};
function input(body,label,value,placeholder){
  if(label)el("label","",label,body);
  var field=el("input","",null,body);field.value=value||"";field.placeholder=placeholder||"";
  field.setAttribute("autocorrect","off");field.setAttribute("autocapitalize","off");
  field.spellcheck=false;field.setAttribute("aria-label",label||placeholder);
  return field;
}
function loadState(s){
  state=s;var title="Новая сессия";by("threads").innerHTML="";
  state.sessions.forEach(function(item){
    if(item.id===state.sessionID)title=item.name;
    row(by("threads"),"chat",item.name,item.id===state.sessionID,function(){change("thread",{id:item.id});});
  });
  text("sessionName",title);text("projectName",state.project);
  text("drawerTitle",state.project);text("choose",state.project);
  history();
}
function change(action,data){
  if(busy)return;
  bridge(action,data,function(s){
    if(s.id!==state.id||s.sessionID!==state.sessionID){
      drafts[state.id+":"+state.sessionID]=prompt.value;
      prompt.value=drafts[s.id+":"+s.sessionID]||"";lastBuild=null;
    }
    sizePrompt();hideSheet();drawer(false);loadState(s);
  });
}
function newThread(){change("thread",{id:""});}
by("plusTask").onclick=by("newThread").onclick=newThread;
function newProject(){
  var body=sheet("Новый проект");
  var field=input(body,"Название","","Например, Таймер");
  el("p","hint","Проект сохранится на iPad. Опишите агенту, какое приложение вы хотите сделать.",body);
  var apply=function(){
    if(!field.value.trim())return notify("Введите название");
    change("new",{name:field.value.trim()});
  };
  button("Отмена",hideSheet);button("Создать",apply,true);field.focus();
  field.onkeydown=function(e){if(e.keyCode===13)apply();};
}
function projectList(){
  var body=sheet("Проекты на iPad");
  state.projects.forEach(function(p){row(body,"folder",p.name,p.id===state.id,function(){change("switch",{id:p.id});});});
  button("Новый проект",newProject,true);
}
by("project").onclick=by("heading").onclick=by("drawerProject").onclick=projectList;
function build(run){
  if(busy)return;
  hideSheet();setBusy(true);show("landing",false);show("chat",true);text("activity","Сборка приложения…");
  bridge(run?"run":"build",{},function(){});
}
function showBuild(){
  if(!lastBuild)return;
  var body=sheet("Сборка",true);
  el("p",lastBuild.ok?"ok":"bad",lastBuild.status||"Вывод компилятора",body);
  el("pre","code",lastBuild.log,body);
  if(state.archive)button("Экспорт IPA",function(){hideSheet();bridge("export");});
  button("Закрыть",hideSheet,true);
}
function actions(){
  if(!state||busy)return;
  var body=sheet(state.project);
  row(body,"paperclip","Добавить файл в запрос",false,function(){
    var list=sheet("Выберите файл");
    state.files.forEach(function(name){row(list,"file",name,false,function(){
      hideSheet();prompt.value+=(prompt.value?" ":"")+"@"+name+" ";sizePrompt();prompt.focus();
    });});
  });
  row(body,"hammer","Собрать приложение",false,function(){build(false);});
  if(caps.installer)row(body,"play","Собрать и запустить",false,function(){build(true);});
  if(lastBuild)row(body,"terminal","Журнал сборки",false,showBuild);
  if(state.archive)row(body,"export","Экспортировать IPA",false,function(){hideSheet();bridge("export");});
  if(state.canUndo)row(body,"undo","Вернуть прошлую версию "+state.file,false,function(){
    var box=sheet("Отменить правку?");
    el("p","hint","Вернуть предыдущую версию "+state.file+"?",box);
    button("Отмена",hideSheet);button("Вернуть",function(){change("undo",{file:state.file});},true);
  });
  row(body,"sliders","Провайдер и модель",false,settings);
  row(body,"tablet","Среда разработки",false,device);
}
by("actions").onclick=by("options").onclick=actions;
function device(){
  var body=sheet("Среда разработки");
  el("p","hint","Сборка и подпись выполняются на устройстве. В режиме Build в запрос входит текущий файл до 12 тысяч символов. Провайдер получает текст задачи, файлы по запросу агента и результаты инструментов.",body);
  [["compiler","Компилятор armv7"],["signer","Подпись ldid"],["installer","Установка appinst"]].forEach(function(pair){
    el("p",caps[pair[0]]?"ok":"bad",pair[1]+(caps[pair[0]]?" · есть":" · не найден"),body);
  });
  if(caps.compiler&&caps.root)el("p","hint",caps.root,body);
  if(!caps.installer)el("p","hint","После сборки доступен экспорт IPA. Для запуска на устройстве нужен установленный appinst.",body);
  el("p","hint","OpenCode · SDK 2.6.7. Проекты сохраняются в Documents/OpenCode9.",body);
  button("Готово",hideSheet,true);
}
click("info",device);
function setModel(settings){config=settings||{};text("modelLabel",config.model||"Выбрать модель");}
function settings(){
  if(busy)return;
  var body=sheet("Провайдер и модель");
  var filter=input(body,"Провайдер","","Найти по названию");
  var providers=el("select","",null,body);providers.setAttribute("aria-label","Провайдер");
  var select=el("div","",null,body);
  var custom=el("div","",null,body);
  var base=input(custom,"Базовый адрес API","","https://server.example/v1");
  var manual=input(custom,"ID модели","","model-id");
  var status=el("p","hint","",body);
  var controls=el("div","",null,body);
  var keyButton=el("button","",null,controls);
  var remove=el("button","bad","Удалить ключ",controls);
  var chosen,models;
  function params(){
    return {provider:chosen.id,model:chosen.custom?manual.value.trim():models.value,base:base.value.trim()};
  }
  function update(){
    if(!chosen)return;
    var val=params(),free=chosen.id==="opencode"&&/-free$/.test(val.model);
    var currentBase=val.base;
    if(!chosen.custom){
      chosen.rows.some(function(r){if(r[0]!==val.model)return false;currentBase=chosen.endpoints[r[1]].base;return true;});
    }
    var hasKey=config.hasKey&&config.provider===val.provider&&config.base===currentBase;
    keyButton.style.display=free?"none":"";
    remove.style.display=hasKey&&!free?"":"none";
    keyButton.textContent=hasKey?"Сменить API-ключ":"Ввести API-ключ";
    status.textContent=free?"Бесплатный пул OpenCode. Доступ и лимиты определяет сервис. Платная замена не выбирается.":(chosen.custom?"Для локального сервера ключ необязателен. Для удалённого API используйте HTTPS.":(hasKey?"Ключ для провайдера задан.":"Нужен API-ключ провайдера. Провайдер может списать средства за запросы."));
  }
  function submit(key,erase){
    if(!chosen)return;
    var data=params();data.enterKey=!!key;data.removeKey=!!erase;
    if(!data.model)return notify("Укажите модель.");
    bridge("profile",data,function(r){if(r.cancel)return;setModel(r.settings);hideSheet();notify(r.note);});
  }
  keyButton.onclick=function(){submit(true,false);};remove.onclick=function(){submit(false,true);};
  manual.oninput=base.oninput=update;
  function pick(){
    chosen=catalog[Number(providers.value)];
    select.innerHTML="";custom.style.display=chosen&&chosen.custom?"":"none";
    if(!chosen)return;
    if(chosen.custom){
      base.value=chosen.id===config.provider?config.base:"";
      manual.value=chosen.id===config.provider?config.model:"";
    }else{
      var search=input(select,"Модель","","Фильтр по ID");
      models=el("select","",null,select);models.setAttribute("aria-label","Модель");
      var list=function(){
        var term=search.value.toLowerCase(),sel=chosen.id===config.provider?config.model:"";
        models.innerHTML="";
        var rows=chosen.rows.filter(function(r){return r[0].toLowerCase().indexOf(term)>=0;});
        if(chosen.id==="opencode"){
          rows.sort(function(a,b){return Number(/-free$/.test(b[0]))-Number(/-free$/.test(a[0]));});
          if(!sel)sel="deepseek-v4.1-flash-free";
        }
        rows.forEach(function(r){var opt=el("option","",r[0],models);opt.value=r[0];opt.selected=r[0]===sel;});
        update();
      };
      models.onchange=update;search.oninput=list;list();
    }
    update();
  }
  function populate(){
    var term=filter.value.toLowerCase();
    providers.innerHTML="";
    catalog.forEach(function(p,index){
      if((p.name+" "+p.id).toLowerCase().indexOf(term)<0)return;
      var opt=el("option","",p.name+(p.custom?" · свой адрес":"  ·  "+p.rows.length),providers);
      opt.value=String(index);opt.selected=p.id===config.provider;
    });
    if(!providers.options.length){select.innerHTML="";custom.style.display="none";chosen=null;controls.style.display="none";status.textContent="Нет совпадений.";return;}
    controls.style.display="";pick();
  }
  providers.onchange=pick;filter.oninput=populate;populate();
  button("Бесплатно",function(){
    filter.value="opencode";populate();
    providers.value=String(catalog.map(function(p){return p.id;}).indexOf("opencode"));
    pick();
    var term=select.querySelector("input");
    if(term){term.value="-free";term.oninput();}
    body.scrollTop=0;
  });
  button("Свой API",function(){
    filter.value="";populate();providers.value=String(catalog.length-3);pick();
    body.scrollTop+=custom.getBoundingClientRect().top-body.getBoundingClientRect().top-10;
  });
  button("Выбрать",function(){submit(false,false);},true);
}
by("settings").onclick=by("model").onclick=settings;

function atEnd(){return chat.scrollHeight-chat.scrollTop-chat.offsetHeight<78;}
function scrollEnd(){chat.scrollTop=chat.scrollHeight;}
function details(container,heading,content,good,bad){
  var summary=el("button","summary",null,container);
  el("i","",null,summary).innerHTML=icon("file");
  el("span","",heading,summary);
  el("span","counts ok",good||"",summary);
  if(bad)el("span","bad"," −"+bad,summary);
  el("i","",null,summary).innerHTML=icon("chevron");
  var block=el("div","hide",null,container);
  content(block);
  summary.onclick=function(){block.classList.toggle("hide");};
}
function inline(container,value){
  var parts=value.split(/(\*\*[^*\n]+\*\*|\x60[^\x60\n]+\x60)/g);
  parts.forEach(function(s,index){
    if(!(index%2))container.appendChild(document.createTextNode(s));
    else if(s.charAt(0)==="*")el("strong","",s.slice(2,-2),container);
    else el("code","",s.slice(1,-1),container);
  });
}
function formatted(container,value){
  var pieces=value.split(/\x60\x60\x60/);
  pieces.forEach(function(s,index){
    if(index%2){
      var pos=s.indexOf("\n"),language=pos>0&&pos<30?s.slice(0,pos):"";
      details(container,language?"Код · "+language:"Показать код",function(b){el("pre","code",language?s.slice(pos+1):s,b);});
    }else if(s)inline(container,s.replace(/^\s*[-*] /gm,"• "));
  });
}
function actionTitle(item){
  var outcomes={saved:"Сохранено",declined:"Правка отклонена",error:"Правка не применена",unchanged:"Без изменений"};
  return outcomes[item.outcome]||verbs[item.name]||item.name;
}
function operations(parent,list){
  if(!list||!list.length)return;
  var box=el("div","toolgroup",null,parent);
  var label=el("button","summary",null,box);
  el("i","",null,label).innerHTML=icon("terminal");
  el("span","",list.length===1?actionTitle(list[0]):"Действия агента",label);
  el("span","counts",String(list.length),label);
  el("i","",null,label).innerHTML=icon("chevron");
  var panel=el("div","hide",null,box);
  list.forEach(function(o){
    var line=el("div","op",null,panel);
    el("b","",actionTitle(o),line);
    if(o.path)line.appendChild(document.createTextNode("  "+o.path));
  });
  label.onclick=function(){panel.classList.toggle("hide");};
}
function fact(parent,status,current){
  var node=el("div","fact",null,parent);
  el("i","",null,node).innerHTML=icon(status.indexOf("без установки")>=0?"check":"terminal");
  el("span","",status,node);
  if(current&&lastBuild&&lastBuild.status===status){
    el("button","loglink","Журнал",node).onclick=showBuild;
  }
  if(current&&state.archive&&status.indexOf("без установки")>=0){
    var launch=el("button","",caps.installer?"Запустить":"Экспорт IPA",node);
    launch.onclick=function(){if(caps.installer)build(true);else bridge("export");};
  }
}
function message(m){
  var node=el("div","entry "+m.role,null,feed);
  if(m.role==="user"){node.textContent=m.text;return;}
  operations(node,m.tools);
  if(m.text)formatted(el("div","words",null,node),m.text);
  if(m.error)el("div","err",m.error,node);
  if(m.status)fact(node,m.status,m===state.history[state.history.length-1]);
}
function history(){
  var empty=!state.history.length&&!lastBuild;
  show("landing",empty);show("chat",!empty);
  feed.innerHTML="";live=null;steps=null;
  state.history.forEach(message);
  var recent=state.history[state.history.length-1];
  if(lastBuild&&(!recent||!recent.status||lastBuild.status!==recent.status)){
    var row=el("button","buildrow",null,feed);
    el("i","",null,row).innerHTML=icon("hammer");
    el("span","",lastBuild.status||"Журнал сборки",row);
    el("span","counts "+(lastBuild.ok?"ok":"bad"),lastBuild.ok?"Готово":"Ошибка",row);
    el("i","",null,row).innerHTML=icon("chevron");
    row.onclick=showBuild;
  }
  scrollEnd();
}
function decision(ok){
  var id=approval;approval="";hideSheet();
  bridge("decision",{id:id,allow:ok});
}
function review(e){
  approval=e.id;
  var body=sheet(e.name==="run"?"Установить и открыть?":"Применить изменения?",true);
  if(e.name==="run"){
    el("p","hint","Проект «"+e.project+"» будет установлен на этот iPad. Предыдущая сборка этого проекта обновится.",body);
  }else{
    var a=e.before?e.before.split("\n"):[],b=e.after?e.after.split("\n"):[],top=0,bottom=0;
    while(top<a.length&&top<b.length&&a[top]===b[top])top++;
    while(bottom<a.length-top&&bottom<b.length-top&&a[a.length-bottom-1]===b[b.length-bottom-1])bottom++;
    el("p","hint",!e.after?"Агент предлагает очистить файл.":!e.before?"Агент предлагает добавить файл.":"Агент предлагает изменить файл проекта.",body);
    details(body,e.path,function(block){
      if(a.length-bottom>top)el("pre","code remove",a.slice(top,a.length-bottom).join("\n"),block);
      if(b.length-bottom>top)el("pre","code added",b.slice(top,b.length-bottom).join("\n"),block);
    },"+"+(b.length-top-bottom),a.length-top-bottom);
  }
  button("Отклонить",function(){decision(false);});
  button(e.name==="run"?"Установить":"Применить",function(){decision(true);},true);
}
function eventReceived(e){
  if(e.kind==="notice"){notify(e.text);return;}
  if(e.kind==="import"){
    var box=sheet("Импорт в «"+state.project+"»");
    var name=input(box,"Сохранить как",e.file,"Example.m");
    button("Отмена",hideSheet);
    button("Добавить",function(){
      if(state.files.indexOf(name.value.trim())>=0){notify("Укажите новое имя файла.");return;}
      change("save",{file:name.value.trim(),source:e.source});
    },true);
    return;
  }
  if(e.kind==="approval"){review(e);return;}
  var follow=atEnd();
  if(e.kind==="step")text("activity","Агент работает · шаг "+e.step);
  if(e.kind==="text"){
    if(!live)live=el("div","entry words",null,feed);
    live.raw=(live.raw||"")+e.text;
    live.textContent="";
    formatted(live,live.raw);
  }
  if(e.kind==="tool"){
    if(!steps)steps=el("div","op",null,feed);
    steps.textContent=(verbs[e.name]||"Выполнение")+(e.path?"  "+e.path:"");
    text("activity",verbs[e.name]||"В работе");live=null;
  }
  if(e.kind==="saved"){
    lastBuild=null;state.file=e.file;state.files=e.files;state.canUndo=e.canUndo;
  }
  if(e.kind==="build"){
    if(!e.working)lastBuild=e;
    text("activity",e.working?"Сборка приложения…":e.status||"Сборка завершена");
  }
  if(follow)scrollEnd();
}
function changeMode(value){
  plan=value;text("mode",plan?"Plan":"Build");by("mode").classList.toggle("plan",value);
  prompt.placeholder=plan?"Что изучить или спланировать?":"Что хотите сделать?";
}
click("mode",function(){
  var body=sheet("Режим агента");
  row(body,"hammer","Build · изменять и собирать",!plan,function(){changeMode(false);hideSheet();});
  row(body,"plan","Plan · только чтение",plan,function(){changeMode(true);hideSheet();});
});
function sizePrompt(){
  prompt.style.height="auto";
  prompt.style.height=Math.min(155,Math.max(58,prompt.scrollHeight))+"px";
  by("send").disabled=!busy&&!prompt.value.trim();
}
prompt.oninput=sizePrompt;
function submit(){
  if(busy){bridge("stop");text("activity","Остановка…");return;}
  var request=prompt.value.trim();
  if(!request){prompt.focus();return;}
  if(!config.model){settings();return;}
  setBusy(true);
  bridge("prompt",{text:request,mode:plan?"plan":"build"},function(){
    show("landing",false);show("chat",true);
    prompt.value="";delete drafts[state.id+":"+state.sessionID];sizePrompt();prompt.blur();
    message({role:"user",text:request});live=null;steps=null;
    text("sessionName",request.slice(0,42));scrollEnd();
  });
}
click("send",submit);
document.addEventListener("keydown",function(e){
  if(e.keyCode===27){if(approval)decision(false);else{hideSheet();drawer(false);}}
  if(e.keyCode===13&&(e.metaKey||e.ctrlKey)&&document.activeElement===prompt){e.preventDefault();submit();}
});
bridge("boot",{},function(r){
  caps=r.capabilities;catalog=r.catalog;setModel(r.settings);
  text("deviceText","iOS "+r.os+" · armv7");
  loadState(r.state);setBusy(false);
});
})();
