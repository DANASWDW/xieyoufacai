const assert=require('node:assert/strict'), fs=require('node:fs'), vm=require('node:vm');
const f=fs.readFileSync(new URL('../Annan-WinterDesk-Preview.html','file://'+__filename),'utf8');
const script=f.match(/<script>([\s\S]*?)<\/script>/)[1];
const stage={left:0,top:0,width:680,height:450};
const box={left:43,top:85,width:310,height:250};
let calls=0;
const g=new Proxy({}, {get:(t,k)=>t[k]??(()=>{calls++}),set:(t,k,v)=>(t[k]=v,true)});
function el(id){return {id,children:[],style:{},attrs:{},handlers:{},classList:{add(){}},
 value:'Cabin',get selectedOptions(){return [{textContent:{Cabin:'蓝夜木屋',Aurora:'极光森林',Twilight:'暮色灯火'}[this.value]}]},
 getBoundingClientRect:()=>id==='ledge'?box:stage,getContext:()=>g,
 setAttribute(k,v){this.attrs[k]=String(v)},addEventListener(k,v){this.handlers[k]=v},
 append(child){this.children.push(child)},click(){if(!this.disabled)(this.onclick??this.handlers.click)?.()}};}
const ids=Object.fromEntries(['stage','ledge','fx','timer','theme','note','snow','lights','border','man','clear','calhint','doors','gift'].map(k=>[k,el(k)]));
class FixedDate extends Date{constructor(...a){super(...(a.length?a:['2026-12-04T12:00:00Z']))}}
const draws=[];
const sandbox={document:{getElementById:id=>ids[id],createElement:()=>el('button')},Date:FixedDate,
 matchMedia:()=>({matches:false}),devicePixelRatio:1,ResizeObserver:class{observe(){}},requestAnimationFrame:cb=>(draws.push(cb),draws.length)};
vm.runInNewContext(script,sandbox);
draws.shift()(100);draws.shift()(140);
assert.ok(calls>100);
assert.match(ids.timer.textContent,/21 天/);
assert.equal(ids.doors.children.length,25);
assert.equal(ids.doors.children.filter(b=>!b.disabled).length,4);
ids.doors.children[0].click();assert.match(ids.gift.textContent,/暖灯/);
ids.doors.children[8].click();assert.match(ids.gift.textContent,/^1 ·/);
ids.theme.value='Aurora';ids.theme.handlers.change();assert.equal(ids.note.textContent,'当前：极光森林');
assert.match(ids.stage.style.backgroundImage,/data:image\/jpeg;base64/);
ids.snow.click();assert.equal(ids.snow.attrs['aria-pressed'],'false');
ids.lights.click();ids.border.click();assert.equal(ids.lights.attrs['aria-pressed'],'true');
ids.man.click();assert.equal(ids.man.attrs['aria-pressed'],'false');
ids.clear.click();assert.equal(ids.note.textContent,'窗沿积雪已清除');
console.log('Offline page JS: drawing, background, toggles, cleared snow, unlocked/locked doors, and countdown passed (DOM/canvas harness).');
