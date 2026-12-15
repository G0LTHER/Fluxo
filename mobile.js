/* Fluxo celular: menu de baixo com "+" no centro, painel Config, seletor de registro e teclado */
(function(){
  var page=(location.pathname.split('/').pop()||'index.html').replace('.html','');
  if(page==='index'||page==='')return;
  var mq=window.matchMedia('(max-width: 760px)'),modoCel=mq.matches;
  var troca=function(){if(mq.matches!==modoCel)location.reload();};
  if(mq.addEventListener)mq.addEventListener('change',troca);else if(mq.addListener)mq.addListener(troca);
  if(!modoCel)return;
  document.documentElement.classList.add('fx-'+page);
  var $=function(id){return document.getElementById(id);};
  var P={
    home:'<path d="M3 12l9-9 9 9M5 10v10h5v-5h4v5h5V10"/>',
    esc:'<path d="M8 6h13M8 12h13M8 18h13M3 6h.01M3 12h.01M3 18h.01"/>',
    cal:'<rect x="3" y="4" width="18" height="18" rx="2"/><path d="M16 2v4M8 2v4M3 10h18M7 14h6M11 18h6"/>',
    mais:'<path d="M12 5v14M5 12h14"/>',
    cfg:'<circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.7 1.7 0 00.3 1.8l.1.1a2 2 0 11-2.8 2.8l-.1-.1a1.7 1.7 0 00-1.8-.3 1.7 1.7 0 00-1 1.5V21a2 2 0 01-4 0v-.1a1.7 1.7 0 00-1.1-1.5 1.7 1.7 0 00-1.8.3l-.1.1a2 2 0 11-2.8-2.8l.1-.1a1.7 1.7 0 00.3-1.8 1.7 1.7 0 00-1.5-1H3a2 2 0 010-4h.1a1.7 1.7 0 001.5-1.1 1.7 1.7 0 00-.3-1.8l-.1-.1a2 2 0 112.8-2.8l.1.1a1.7 1.7 0 001.8.3H9a1.7 1.7 0 001-1.5V3a2 2 0 014 0v.1a1.7 1.7 0 001 1.5 1.7 1.7 0 001.8-.3l.1-.1a2 2 0 112.8 2.8l-.1.1a1.7 1.7 0 00-.3 1.8V9a1.7 1.7 0 001.5 1H21a2 2 0 010 4h-.1a1.7 1.7 0 00-1.5 1z"/>',
    perfil:'<path d="M20 21v-2a4 4 0 00-4-4H8a4 4 0 00-4 4v2"/><circle cx="12" cy="7" r="4"/>',
    pessoas:'<path d="M17 21v-2a4 4 0 00-4-4H5a4 4 0 00-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M23 21v-2a4 4 0 00-3-3.9M16 3.1a4 4 0 010 7.8"/>',
    aparencia:'<circle cx="12" cy="12" r="5"/><path d="M12 1v2M12 21v2M4.2 4.2l1.4 1.4M18.4 18.4l1.4 1.4M1 12h2M21 12h2M4.2 19.8l1.4-1.4M18.4 5.6l1.4-1.4"/>',
    recuperacao:'<rect x="3" y="11" width="18" height="11" rx="2"/><path d="M7 11V7a5 5 0 0110 0v4"/>',
    armazenamento:'<ellipse cx="12" cy="5" rx="9" ry="3"/><path d="M21 12c0 1.7-4 3-9 3s-9-1.3-9-3M3 5v14c0 1.7 4 3 9 3s9-1.3 9-3V5"/>',
    chat:'<path d="M21 15a2 2 0 01-2 2H7l-4 4V5a2 2 0 012-2h14a2 2 0 012 2z"/>',
    moon:'<path d="M21 12.8A9 9 0 1111.2 3a7 7 0 009.8 9.8z"/>',
    voltar:'<path d="M15 18l-6-6 6-6"/>',
    chev:'<path d="M9 18l6-6-6-6"/>',
    sair:'<path d="M9 21H5a2 2 0 01-2-2V5a2 2 0 012-2h4M16 17l5-5-5-5M21 12H9"/>',
    faa:'<path d="M9 5H7a2 2 0 00-2 2v12a2 2 0 002 2h10a2 2 0 002-2V7a2 2 0 00-2-2h-2M9 5a2 2 0 012-2h2a2 2 0 012 2M9 5a2 2 0 002 2h2a2 2 0 002-2m-6 9l2 2 4-4"/>',
    same:'<path d="M3 7a2 2 0 012-2h4l2 2h8a2 2 0 012 2v8a2 2 0 01-2 2H5a2 2 0 01-2-2V7z"/>',
    prov:'<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    obito:'<path d="M12 3v18M7 8h10"/>'
  };
  var svg=function(k){return '<svg viewBox="0 0 24 24" aria-hidden="true">'+P[k]+'</svg>';};

  /* ---- menu de baixo: Início | Escala | + | Agenda | Config ---- */
  var T=[
    {k:'dash',t:'Início',i:'home'},
    {k:'escala',t:'Escala',i:'esc',href:'escala.html',b:'sb-escala-badge'},
    {k:'mais',t:'Novo registro',i:'mais',mais:true},
    {k:'chat',t:'Chat',i:'chat',chat:true,b:'cf-badge'},
    {k:'perfil',t:'Config',i:'cfg',cfg:true,b:'sb-perfil-badge'}
  ];
  var nav=document.createElement('nav');nav.className='fx-nav';nav.setAttribute('aria-label','Navegação principal');
  T.forEach(function(x){
    var b=document.createElement('button');b.type='button';b.dataset.k=x.k;b.title=x.t;b.setAttribute('aria-label',x.t);
    if(x.mais)b.className='mais';
    b.innerHTML=svg(x.i)+'<span>'+x.t+'</span>'+(x.b?'<i hidden></i>':'');
    b.onclick=function(){
      if(x.mais)return abrir(pNovo);
      if(x.chat){var f=$('cf-fab');if(f){f.click();}else{sessionStorage.setItem('fluxo_chat','1');location.href='menu.html';}return;}
      if(x.cfg)return abrirConf();
      if(x.k==='dash'){
        if(page==='menu'&&window.mudarAbaMenu){window.mudarAbaMenu('dash');scrollTo({top:0,behavior:'smooth'});}
        else{sessionStorage.setItem('fluxo_aba','dash');location.href='menu.html';}
      }else if(page!==x.k)location.href=x.href;
    };
    nav.appendChild(b);
  });

  /* ---- painéis flutuantes (Config e Novo registro) ---- */
  var fundo,pNovo,conf;
  function fechar(){fundo.classList.remove('on');pNovo.classList.remove('on');fecharConf();}
  function abrir(p){fundo.classList.add('on');p.classList.add('on');}
  function painel(titulo,itens,acao,aria){
    var p=document.createElement('div');p.className='fx-cfg';p.setAttribute('role','dialog');p.setAttribute('aria-label',aria);
    p.innerHTML='<h3>'+titulo+'</h3>';
    itens.forEach(function(c){
      var b=document.createElement('button');b.type='button';if(c[0]==='sair')b.className='sair';
      b.innerHTML='<span class="ic">'+svg(c[0])+'</span><span class="tx"><b>'+c[1]+'</b><small>'+c[2]+'</small></span>';
      b.onclick=function(){fechar();acao(c[0]);};p.appendChild(b);
    });
    document.body.appendChild(p);return p;
  }
  var CFG=[['perfil','Meu perfil','Seus dados na conta'],['pessoas','Pessoas','Amigos e conexões'],['aparencia','Aparência','Tema claro ou escuro'],['recuperacao','Segurança','Senha e e-mail de recuperação'],['armazenamento','Armazenamento','Arquivos e espaço usado'],['sair','Sair da conta','Encerrar a sessão neste aparelho']];
  var NOVO=[['faa','FAA','Cole as mensagens com nomes e datas'],['same','SAME','Lista de pastas e nomes'],['prov','Provisória','Lista de números de pastas'],['obito','Óbito','Lista de números de pastas']];
  function irCfg(k){
    if(k==='sair'){
      if(window.sair)window.sair();
      else if(page==='perfil'&&window.sairApp)window.sairApp();
      else{sessionStorage.setItem('fluxo_sair','1');location.href='menu.html';}
      return;
    }
    if(page==='perfil'&&window.mudarAba){window.mudarAba(k);scrollTo({top:0});}
    else location.href='perfil.html#'+k;
  }
  /* ---- tela de configuração (lista em grupos, com interruptor de modo escuro) ---- */
  var ROWS=[
    ['REGISTROS',[['faa','FAAs','ic-pink','faa'],['sameprov','SAME / Provisória / Óbito','ic-indigo','same']]],
    ['CONTA',[['perfil','Meu perfil','ic-gray','perfil'],['pessoas','Pessoas','ic-purple','pessoas'],['recuperacao','Segurança','ic-green','recuperacao']]],
    ['PREFERÊNCIAS',[['tema','Modo escuro','ic-dark','moon'],['armazenamento','Armazenamento','ic-orange','armazenamento']]],
    ['SESSÃO',[['sair','Sair da conta','ic-red','sair']]]
  ];
  var escuro=function(){return document.documentElement.getAttribute('data-theme')==='dark';};
  function pintarSwitch(){var sw=$('fxc-sw');if(sw)sw.classList.toggle('on',escuro());}
  function trocarTema(){var n=escuro()?'light':'dark';document.documentElement.setAttribute('data-theme',n);try{localStorage.setItem('fluxo_tema',n);}catch(e){}pintarSwitch();}
  function montarConf(){
    conf=document.createElement('div');conf.className='fx-conf';conf.hidden=true;conf.setAttribute('role','dialog');conf.setAttribute('aria-label','Configurações');
    var h='<button type="button" class="fx-conf-voltar" aria-label="Voltar">'+svg('voltar')+'</button><div class="fx-conf-topo"><div class="fx-av" id="fxc-av"></div><b id="fxc-nome"></b><span id="fxc-sub"></span></div>';
    ROWS.forEach(function(sec){
      h+='<div class="fx-sec">'+sec[0]+'</div><div class="fx-lista">';
      sec[1].forEach(function(r){
        h+='<button type="button" class="fx-row" data-r="'+r[0]+'"><span class="fx-ic '+r[2]+'">'+svg(r[3])+'</span><span class="fx-rt">'+r[1]+'</span>'+
          (r[0]==='tema'?'<span class="fx-sw" id="fxc-sw"><i></i></span>':(r[0]==='pessoas'?'<em id="fxc-bd" hidden></em>':'')+'<span class="fx-ch">'+svg('chev')+'</span>')+'</button>';
      });
      h+='</div>';
    });
    conf.innerHTML=h;document.body.appendChild(conf);
    conf.addEventListener('click',function(e){
      var b=e.target.closest('button');if(!b)return;
      if(b.classList.contains('fx-conf-voltar'))return fecharConf();
      var k=b.dataset.r;if(k==='tema')return trocarTema();
      fecharConf();
      if(k==='faa')irRegistro('faa');else if(k==='sameprov')irRegistro('same');else irCfg(k);
    });
  }
  async function dadosConta(){
    var r={nome:'',sub:'',foto:''};
    try{
      var c=(typeof db!=='undefined')?db:null;
      if(c){
        var u=(await c.auth.getUser()).data.user;
        if(u){
          var q=await c.from('perfis').select('nome,usuario,foto,email_contato').eq('user_id',u.id).maybeSingle();
          var p=q&&q.data&&!Array.isArray(q.data)?q.data:null;
          if(p){r.nome=p.nome||p.usuario||'';r.sub=p.email_contato||(p.usuario?'@'+p.usuario:'');r.foto=p.foto||'';}
          else r.nome=(u.user_metadata&&u.user_metadata.nome)||'';
          if(!r.sub)r.sub=u.email||'';
        }
      }
    }catch(e){}
    var n=$('mc-nome');if(!r.nome&&n)r.nome=n.textContent.trim();
    return r;
  }
  async function abrirConf(){
    if(!conf)return;
    var bd=$('sb-perfil-badge'),el=$('fxc-bd');
    if(el){var t=bd?bd.textContent.trim():'';el.hidden=!(bd&&!bd.hidden&&t);el.textContent=t;}
    pintarSwitch();conf.hidden=false;document.body.style.overflow='hidden';
    var d=await dadosConta(),av=$('fxc-av');
    $('fxc-nome').textContent=d.nome||'Sua conta';$('fxc-sub').textContent=d.sub||'';
    var ini=(d.nome||'?').trim().charAt(0).toUpperCase();
    if(d.foto){av.innerHTML='<img alt="" src="'+String(d.foto).replace(/"/g,'&quot;')+'">';av.firstChild.onerror=function(){av.textContent=ini;};}
    else av.textContent=ini;
  }
  function fecharConf(){if(conf){conf.hidden=true;}document.body.style.overflow='';}

  /* abre a tela de registro já no tipo escolhido: faa | same | prov | obito */
  function irRegistro(k){
    if(!(page==='menu'&&window.mudarAbaMenu)){sessionStorage.setItem('fluxo_novo',k);location.href='menu.html';return;}
    if(k==='faa')window.mudarAbaMenu('faa');
    else{var sel=$('tipo-entrada');if(sel)sel.value=k;window.mudarAbaMenu('sameprov');}
    scrollTo({top:0,behavior:'smooth'});
  }

  var ola=null,seg=null,SEG=[['faa','FAAs'],['same','SAME'],['prov','Provisória'],['obito','Óbito']];
  function init(){
    fundo=document.createElement('div');fundo.className='fx-cfg-fundo';fundo.onclick=fechar;document.body.appendChild(fundo);
    pNovo=painel('Novo registro',NOVO,irRegistro,'Novo registro');
    montarConf();
    document.addEventListener('keydown',function(e){if(e.key==='Escape')fechar();});
    document.body.appendChild(nav);
    if(sessionStorage.getItem('fluxo_sair')==='1'&&page==='menu'){sessionStorage.removeItem('fluxo_sair');setTimeout(function(){window.sair&&window.sair();},600);}
    var aba=sessionStorage.getItem('fluxo_aba'),novo=sessionStorage.getItem('fluxo_novo');
    if(page==='menu'&&sessionStorage.getItem('fluxo_chat')==='1'){sessionStorage.removeItem('fluxo_chat');setTimeout(function(){var f=$('cf-fab');if(f)f.click();},1200);}
    if(page==='menu'){
      if(aba){sessionStorage.removeItem('fluxo_aba');setTimeout(function(){window.mudarAbaMenu&&window.mudarAbaMenu(aba);},500);}
      if(novo){sessionStorage.removeItem('fluxo_novo');setTimeout(function(){irRegistro(novo);},600);}
      var main=document.querySelector('.main-content');
      if(main){
        ola=document.createElement('div');ola.className='fx-ola';ola.innerHTML='<h2></h2><p>Veja como está o seu dia.</p>';main.insertBefore(ola,main.firstChild);
        seg=document.createElement('div');seg.className='fx-seg';seg.setAttribute('role','tablist');
        SEG.forEach(function(x){var b=document.createElement('button');b.type='button';b.dataset.t=x[0];b.textContent=x[1];b.onclick=function(){irRegistro(x[0]);};seg.appendChild(b);});
        main.insertBefore(seg,ola.nextSibling);
      }
    }
    tick();setInterval(tick,1500);
  }
  function tick(){
    var ativo=page,tipo='';
    if(page==='menu'){
      var s=document.querySelector('.sb-item.active'),sid=s?s.id:'',sel=$('tipo-entrada');
      tipo=sid==='sb-faa'?'faa':sid==='sb-sameprov'?(sel?sel.value:'same'):'';
      ativo=tipo?'registro':'dash';
    }
    nav.querySelectorAll('button').forEach(function(b,n){
      if(!T[n].mais)b.classList.toggle('on',b.dataset.k===ativo);
      var id=T[n].b;
      if(id){var o=$(id),i=b.querySelector('i');if(o&&i){i.hidden=o.hidden;i.textContent=o.textContent;}}
    });
    if(ola){
      var h=new Date().getHours(),sd=h<12?'Bom dia':h<18?'Boa tarde':'Boa noite';
      var n=$('mc-nome'),nome=n?n.textContent.trim().split(' ')[0]:'';if(nome==='Sua')nome='';
      ola.querySelector('h2').textContent=sd+(nome?', '+nome:'');
      ola.classList.toggle('on',ativo==='dash');
      seg.classList.toggle('on',ativo==='registro');
      seg.querySelectorAll('button').forEach(function(b){b.classList.toggle('on',b.dataset.t===tipo);});
    }
    var chat=document.querySelector('.cf-panel');
    nav.classList.toggle('fx-off',!!(chat&&!chat.hidden));
  }

  /* teclado aberto: a barra continua visível, logo acima do teclado */
  if(window.visualViewport){
    var ajustar=function(){
      var v=window.visualViewport,sob=Math.max(0,Math.round(window.innerHeight-(v.height+v.offsetTop)));
      nav.style.transform='translate(-50%,'+(-sob)+'px)';
    };
    window.visualViewport.addEventListener('resize',ajustar);
    window.visualViewport.addEventListener('scroll',ajustar);
  }
  document.addEventListener('focusin',function(e){
    var t=e.target;
    if(/^(INPUT|TEXTAREA|SELECT)$/.test(t.tagName)&&!/checkbox|radio|button|file/.test(t.type||''))
      setTimeout(function(){try{t.scrollIntoView({block:'center',behavior:'smooth'});}catch(x){}},350);
  });
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',init);else init();
})();
