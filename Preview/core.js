"use strict";
function season(y,m,d){
  const thisDay=Date.UTC(y,m-1,d), christmas=Date.UTC(y+(m===12&&d>25?1:0),11,25);
  return {days:Math.round((christmas-thisDay)/86400000), unlocked:m===12?Math.min(d,25):0};
}
function hits(oldY,newY,x,r){return oldY<=r.y&&newY>r.y&&x>=r.x&&x<=r.x+r.w;}
function checkedTheme(name){return ["Cabin","Aurora","Twilight"].includes(name)?name:"Cabin";}
function pileIndex(x,r,bins=32){return Math.min(bins-1,Math.max(0,Math.floor((x-r.x)/r.w*bins)));}
if(typeof module!=="undefined") module.exports={season,hits,checkedTheme,pileIndex};
