// Виконується всередині сторінки svitlo.live. Повертає JSON:
// [{date:"YYYY-MM-DD"|null, rows:{"5.2":[0/1/2/-1 × 24 або 48]}}]
(function(){
  var dateRe=/(\d{1,2})\.(\d{1,2})\.(\d{4})/;
  function norm(m){return m[3]+'-'+('0'+m[2]).slice(-2)+'-'+('0'+m[1]).slice(-2)}
  function findDate(t){
    var first=t.querySelector('tr');
    if(first){var m0=(first.textContent||'').match(dateRe);if(m0)return norm(m0)}
    var cap=t.querySelector('caption,thead');
    if(cap){var m=(cap.textContent||'').match(dateRe);if(m)return norm(m)}
    var p=t,steps=0;
    while(p&&steps<60){
      if(p.previousElementSibling){
        p=p.previousElementSibling;
        var txt=p.textContent||'';
        if(txt.length<600){var m2=txt.match(dateRe);if(m2)return norm(m2)}
        if(p.tagName==='TABLE')return null;
      }else{p=p.parentElement}
      steps++;
    }
    return null;
  }
  function code(c){
    var s=((c.textContent||'')+' '+(c.getAttribute('title')||'')+' '+(c.getAttribute('aria-label')||'')+' '+(c.getAttribute('data-status')||'')+' '+(c.className||'')).toLowerCase();
    if(/[✕✖×❌]|\boff\b|outage|no-?power|відключ|немає/.test(s))return 0;
    if(/%|⚠|maybe|possible|можлив|ймовірн/.test(s))return 2;
    if(/[●•⚡]|\bon\b|power|світло є/.test(s))return 1;
    return -1;
  }
  var out=[];
  var tables=document.querySelectorAll('table');
  for(var i=0;i<tables.length;i++){
    var t=tables[i],rows={},trs=t.querySelectorAll('tr');
    for(var r=0;r<trs.length;r++){
      var cells=trs[r].children;
      if(cells.length<25)continue;
      var lt=cells[0].textContent||'';
      if(dateRe.test(lt))continue;
      var lab=lt.match(/(?:^|[^\d.])(\d)\s*[.,]\s*(\d)(?![\d.])/);
      if(!lab)continue;
      var n=cells.length-1>=48?48:24,arr=[];
      for(var k=cells.length-n;k<cells.length;k++)arr.push(code(cells[k]));
      rows[lab[1]+'.'+lab[2]]=arr;
    }
    if(Object.keys(rows).length)out.push({date:findDate(t),rows:rows});
  }
  return JSON.stringify(out);
})();
