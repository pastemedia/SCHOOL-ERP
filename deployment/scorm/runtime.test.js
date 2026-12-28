const test = require("node:test"), assert = require("node:assert/strict"), runtime = require("./runtime.js");
test("1.2 commit, finish and resume",()=>{
  let state={};
  const first=runtime(state,d=>state=d).API;
  assert.equal(first.LMSCommit(""),"false");
  assert.equal(first.LMSInitialize(""),"true");
  assert.equal(first.LMSSetValue("cmi.core.score.raw","84.5"),"true");
  first.LMSSetValue("cmi.core.lesson_location","3");
  first.LMSSetValue("cmi.suspend_data","page3");
  assert.equal(first.LMSFinish(""),"true");
  assert.equal(first.LMSCommit(""),"false");
  const second=runtime(state,()=>{}).API;
  second.LMSInitialize("");
  assert.equal(second.LMSGetValue("cmi.core.entry"),"resume");
  assert.equal(second.LMSGetValue("cmi.core.lesson_location"),"3");
  assert.equal(second.LMSGetValue("cmi.suspend_data"),"page3");
  assert.equal(second.LMSGetValue("cmi.core.score.raw"),"84.5");
});
test("2004 bounds, read-only fields and separate success",()=>{
  let state;
  const api=runtime({},d=>state=d).API_1484_11;
  assert.equal(api.Initialize(""),"true");
  assert.equal(api.SetValue("cmi.progress_measure","1.1"),"false");
  assert.equal(api.GetLastError(),"405");
  assert.equal(api.SetValue("cmi.score.raw","NaN"),"false");
  assert.equal(api.SetValue("cmi.mode","test"),"false");
  assert.equal(api.SetValue("cmi.score.scaled",".95"),"true");
  assert.equal(api.SetValue("cmi.success_status","passed"),"true");
  assert.equal(api.SetValue("cmi.completion_status","completed"),"true");
  assert.equal(api.Terminate(""),"true");
  assert.equal(state.success,"passed");
  assert.equal(state.completion,"completed");
});
test("failed storage does not confirm a save",()=>{
  const api=runtime({},()=>{throw Error();}).API;
  api.LMSInitialize("");
  assert.equal(api.LMSFinish(""),"false");
  assert.equal(api.LMSGetLastError(),"101");
});
test("portable attempts validate lesson identity and values",()=>{
  const saved = data => JSON.stringify({format:1,activity:"abc",data:{version:"2004",...data}});
  const restore = runtime.readAttempt;
  assert.equal(restore(saved({location:"slide 4"}),"abc").location,"slide 4");
  assert.throws(()=>restore(saved({}),"def"));
  assert.throws(()=>restore(saved({mode:"edit"}),"abc"));
  assert.throws(()=>restore(saved({scaled:"7"}),"abc"));
});
