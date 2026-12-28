// A single SCO can use either the 1.2 or 2004 interface, never both at once.
function schoolRuntime(previous, persist) {
  let data = {...previous}, active = false, ended = false, code = "0";
  const errors = {0:"No error",101:"General exception",201:"Invalid argument",
    301:"Not initialized",401:"Not implemented",403:"Read only",404:"Write only",405:"Invalid value"};
  const done = (c = 0, value = "false") => {code = String(c);return c ? value : "true";};
  const write = () => {
    try {persist({...data});return done();}
    catch {return done(101);}
  };
  const api = legacy => {
    const prefix = legacy ? "cmi.core." : "cmi.";
    const fields = new Map([
      [prefix + (legacy ? "lesson_location" : "location"),"location"],
      ["cmi.suspend_data","suspend"],[prefix+"entry","entry"],
      [prefix+"exit","exit"],[prefix+"session_time","time"],
      [prefix+"score.raw","raw"],[prefix+"score.min","min"],[prefix+"score.max","max"],
      [prefix+(legacy?"lesson_status":"completion_status"),"completion"],
      [prefix+(legacy?"lesson_mode":"mode"),"mode"],[prefix+"credit","credit"],
      ["cmi.launch_data","launch"],["cmi.comments","comments"]
    ]);
    if (!legacy) {
      fields.set("cmi.success_status","success");
      fields.set("cmi.score.scaled","scaled");
      fields.set("cmi.progress_measure","progress");
    }
    const collections = {
      interactions: new Set(["id","type","weighting","result","latency",
        ...(legacy ? ["time","student_response"] : ["timestamp","learner_response","description"])]),
      objectives: new Set(["id","score.raw","score.min","score.max",
        ...(legacy ? ["status"] : ["score.scaled","completion_status","success_status","progress_measure","description"])])
    };
    const count = group => {
      let index = 0;
      while (Object.hasOwn(data, "cmi."+group+"."+index+".id")) index++;
      return index;
    };
    const indexed = (name, value) => {
      const match = /^cmi\.(interactions|objectives)\.(0|[1-9]\d{0,2})\.(.+)$/.exec(name);
      if (!match) return done(401,"");
      const [,group,index,field] = match;
      if (!collections[group].has(field)) return done(401,"");
      const total = count(group);
      if (value === undefined) {
        if (legacy && group === "interactions") return done(404,"");
        if (+index >= total) return done(201,"");
        code = "0";
        return data[name] ?? "";
      }
      if (+index > total || (+index === total && field !== "id") || value.length > 4096)
        return done(405);
      if (field === "id") {
        if (!value.trim() || (data[name] && data[name] !== value)) return done(405);
        for (let i=0;i<total;i++) {
          if (i !== +index && data["cmi."+group+"."+i+".id"] === value) return done(405);
        }
      }
      if (field.startsWith("score.") || ["weighting","progress_measure"].includes(field)) {
        if (!/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)$/.test(value) || !Number.isFinite(+value) ||
            (field === "score.scaled" && Math.abs(+value)>1) ||
            (field === "progress_measure" && (+value<0 || +value>1))) return done(405);
      }
      if (field === "success_status" && !["passed","failed","unknown"].includes(value)) return done(405);
      if (field === "completion_status" && !["completed","incomplete","unknown","not attempted"].includes(value)) return done(405);
      if (field === "status" && !["passed","failed","completed","incomplete","browsed","not attempted"].includes(value)) return done(405);
      data[name] = value;
      return done();
    };
    const init = arg => {
      if (arg !== "") return done(201);
      if (active || ended) return done(101);
      active = legacy ? "1.2" : "2004";
      data.version = active;
      return done();
    };
    const ready = () => active === (legacy ? "1.2" : "2004");
    const commit = arg => !ready() ? done(301) : arg !== "" ? done(201) : write();
    const finish = arg => {
      if (commit(arg) !== "true") return "false";
      ended = true;active = false;return done();
    };
    const get = name => {
      if (!ready()) return done(301,"");
      const key = fields.get(name);
      if (!key) {
        for (const group of Object.keys(collections)) {
          if (name === "cmi."+group+"._count") { code="0"; return String(count(group)); }
          if (name === "cmi."+group+"._children") { code="0"; return [...collections[group]].map(f=>f.split(".")[0]).filter((f,i,a)=>a.indexOf(f)===i).join(","); }
        }
        return indexed(name);
      }
      if (["time","exit"].includes(key)) return done(404,"");
      code = "0";
      const defaults = {entry:previous.version ? "resume" : "ab-initio", completion:"not attempted",
        success:"unknown", credit:"credit", mode:"normal"};
      return data[key] ?? defaults[key] ?? "";
    };
    const set = (name,value) => {
      if (!ready()) return done(301);
      const key = fields.get(name);
      if (!key) {
        if (/^cmi\.(interactions|objectives)\.(_count|_children)$/.test(name)) return done(403);
        const result = indexed(name,String(value));
        return result === "" ? "false" : result;
      }
      if (["mode","entry","credit","launch"].includes(key)) return done(403);
      const text = String(value);
      if (text.length > (key === "suspend" ? 64000 : 4096)) return done(405);
      if (["raw","min","max","progress","scaled"].includes(key) &&
          (!/^[+-]?(?:\d+(?:\.\d*)?|\.\d+)$/.test(text) || !Number.isFinite(Number(text)))) return done(405);
      if ((key === "progress" && (+text < 0 || +text > 1)) ||
          (key === "scaled" && Math.abs(+text)>1)) return done(405);
      if (key === "success" && !["passed","failed","unknown"].includes(text)) return done(405);
      if (key === "completion" && !["completed","incomplete","not attempted",
          ...(legacy ? ["browsed","passed","failed"] : ["unknown"])].includes(text)) return done(405);
      data[key] = text;return done();
    };
    const describe = c => errors[c] ?? "Unknown error";
    const diagnostic = c => describe(c || code);
    return legacy ? {LMSInitialize:init,LMSFinish:finish,LMSGetValue:get,LMSSetValue:set,LMSCommit:commit,
      LMSGetLastError:()=>code,LMSGetErrorString:describe,LMSGetDiagnostic:diagnostic} :
      {Initialize:init,Terminate:finish,GetValue:get,SetValue:set,Commit:commit,
      GetLastError:()=>code,GetErrorString:describe,GetDiagnostic:diagnostic};
  };
  return {API:api(true),API_1484_11:api(false),save:()=>active ? write() : done(301)};
}
if (typeof module !== "undefined") module.exports = schoolRuntime;

// A learner can transfer a saved attempt without school credentials or identity data.
function readAttempt(json, activity) {
  const record = JSON.parse(json);
  if (record?.format !== 1 || record.activity !== activity ||
      !["1.2","2004"].includes(record.data?.version)) throw Error("Wrong activity");
  const legacy = record.data.version === "1.2";
  let state;
  const runtime = schoolRuntime({}, v => {state=v;});
  const api = legacy ? runtime.API : runtime.API_1484_11;
  const prefix = legacy ? "cmi.core." : "cmi.";
  const names = new Map(Object.entries({
    location:prefix + (legacy?"lesson_location":"location"), suspend:"cmi.suspend_data",
    completion:prefix + (legacy?"lesson_status":"completion_status"),
    success:"cmi.success_status",progress:"cmi.progress_measure",scaled:"cmi.score.scaled",
    raw:prefix+"score.raw", min:prefix+"score.min", max:prefix+"score.max",
    time:prefix+"session_time", exit:prefix+"exit", comments:"cmi.comments"
  }));
  (api.LMSInitialize ?? api.Initialize)("");
  for (const [key,value] of Object.entries(record.data)) {
    if (key === "version") continue;
    if (/^cmi\.(interactions|objectives)\.\d+\./.test(key)) names.set(key,key);
    if (typeof value !== "string" || !names.has(key) ||
        (api.LMSSetValue ?? api.SetValue)(names.get(key),value) !== "true") throw Error("Invalid field");
  }
  runtime.save();
  return state;
}
if (typeof module !== "undefined") module.exports.readAttempt = readAttempt;
