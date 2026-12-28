"use strict";
// Replay only writes accepted by the standard API. Never hydrate arbitrary
// object graphs or accept an imported score summary as authoritative.
function lessonRuntime(previous, activity, persist, navigate = () => {}) {
  if (previous.version && !previous.writes) return schoolRuntime(previous,persist);
  let save = () => "false";
  function build(legacy) {
    const version = legacy ? "1.2" : "2004";
    const resume = previous.version === version;
    const entry = resume ? "resume" : "ab-initio";
    const settings = {lmsCommitUrl:false, logLevel:5};
    let delivered;
    const sequenced = !legacy && activity.tree;
    if (sequenced) settings.sequencing = {
      activityTree:activity.tree,
      eventListeners:{onActivityDelivery:item=>{delivered=item.id;}}
    };
    const api = legacy ? new Scorm12API(settings) : new Scorm2004API(settings);
    const cmi = {launch_data:activity.launch || ""};
    if (legacy) {
      cmi.core = {entry,credit:"credit",lesson_mode:"normal"};
      if (activity.mastery) cmi.student_data = {mastery_score:activity.mastery};
    } else Object.assign(cmi,{entry, credit:"credit",mode:"normal"});
    api.loadFromJSON({cmi});
    const prefix = legacy ? "LMS" : "";
    const init = prefix+"Initialize", set = prefix+"SetValue";
    const writes = new Map();
    function store() {
      try {
        const model = api.renderCMIToJSONObject().cmi;
        const core = legacy ? model.core : model;
        const state = {version, writes:[...writes], completion:legacy ? core.lesson_status : core.completion_status,
          success:core.success_status, ...core.score};
        for (const group of ["objectives","interactions"]) {
          for (const [i,item] of Object.entries(model[group] || {})) {
            if (item.id) state["cmi."+group+"."+i+".id"] = item.id;
          }
        }
        persist(state);
        return "true";
      } catch { return "false"; }
    }
    function write(key,value) {
      if (typeof key !== "string" || typeof value !== "string" ||
          !/^(cmi|adl)(\.[a-zA-Z_]+|\.[0-9]{1,5})+$/.test(key) ||
          key.split(".").some(k=>k in Object.prototype || k==="prototype")) return "false";
      if (key.startsWith("adl.")) return legacy ? "false" : api[set](key,value);
      const result = api[set](key,value);
      if (result === "true") writes.set(key,value);
      return result;
    }
    const wrapper = {
      [init](arg) {
        if (sequenced && arg==="" && !delivered) {
          if (activity.state && !api.deserializeSequencingState(activity.state)) return "false";
          const current = JSON.parse(api.serializeSequencingState()).sequencing.currentActivity;
          if (current!==activity.identifier) {
            if (!api.processNavigationRequest("choice",activity.identifier) && !current)
              api.processNavigationRequest("start");
            if (delivered!==activity.identifier) {
              if (delivered) navigate("{target="+delivered+"}choice");
              return "false";
            }
          }
          delivered = activity.identifier;
        }
        const result = api[init](arg);
        if (result === "true") {
          if (resume) {
            for (const pair of previous.writes) {
              if (!Array.isArray(pair) || pair.length!==2 || write(...pair)!=="true") throw Error("Invalid attempt");
            }
          }
          save = store;
        }
        return result;
      },
      [set]:write
    };
    for (const name of ["GetValue","GetLastError","GetErrorString","GetDiagnostic"]) {
      wrapper[prefix+name] = api[prefix+name].bind(api);
    }
    for (const name of [prefix+"Commit",legacy?"LMSFinish":"Terminate"]) {
      wrapper[name] = arg => {
        const request = name==="Terminate" ? api.GetValue("adl.nav.request") : "";
        if (api[name](arg)!=="true" || store()!=="true") return "false";
        if (sequenced) {
          try { activity.persistSequence(api.serializeSequencingState()); }
          catch { return "false"; }
          if (delivered && delivered!==activity.identifier) navigate("{target="+delivered+"}choice");
        } else if (request && request!=="_none_") navigate(request);
        return "true";
      };
    }
    return wrapper;
  }
  return {API:build(true),API_1484_11:build(false),save:()=>save()};
}

function importLesson(text,id,activity) {
  const record = JSON.parse(text);
  if (!record?.data?.writes) return readAttempt(text,id);
  const data = record.data;
  if (record.format!==1 || record.activity!==id || !["1.2","2004"].includes(data.version) ||
      !Array.isArray(data.writes) || data.writes.length>50000) throw Error("Invalid progress");
  let result;
  const runtime = lessonRuntime(data,{...activity,tree:null},state=>{result=state;});
  if (data.version==="1.2") runtime.API.LMSInitialize("");
  else runtime.API_1484_11.Initialize("");
  if (runtime.save()!=="true") throw Error("Invalid progress");
  return result;
}
