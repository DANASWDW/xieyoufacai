const test=require("node:test"),assert=require("node:assert/strict");
const {season,hits,checkedTheme,pileIndex}=require("../Preview/core");
test("Advent starts on December 1",()=>{assert.equal(season(2026,11,30).unlocked,0);assert.equal(season(2026,12,1).unlocked,1)});
test("Christmas unlocks all doors",()=>assert.deepEqual(season(2026,12,25),{days:0,unlocked:25}));
test("Countdown rolls forward even across leap years",()=>{assert.equal(season(2027,12,26).days,365);assert.equal(season(2026,12,26).days,364)});
test("Snow collides only when crossing the ledge vertically within bounds",()=>{const r={x:4,y:10,w:20};assert.equal(hits(9,11,8,r),true);assert.equal(hits(9,11,25,r),false);assert.equal(hits(11,13,8,r),false);assert.equal(hits(11,9,8,r),false)});
test("Bin index clamps at both endpoints",()=>{const r={x:4,y:10,w:20};assert.deepEqual([pileIndex(4,r),pileIndex(14,r),pileIndex(24,r)],[0,16,31]);});
test("Unknown background is rejected",()=>{assert.equal(checkedTheme("Aurora"),"Aurora");assert.equal(checkedTheme("https://remote.invalid"),"Cabin")});
