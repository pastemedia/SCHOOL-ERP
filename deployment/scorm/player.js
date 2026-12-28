"use strict";
(async () => {
  const element = id => document.getElementById(id);
  const say = text => {element("status").textContent = text;};
  try {
    const response = await fetch("activities.json",{cache:"no-store"});
    if (!response.ok) throw Error();
    const activities = await response.json();
    const id = location.hash.slice(1);
    if (!Object.hasOwn(activities,id)) throw Error();
    const activity = activities[id];
    const base = new URL("./",location.href);
    const sequenceKey = "omega-course:"+base.pathname+Object.keys(activities)[0];
    if (activity.sequenced) {
      const tree = await fetch("sequence.json",{cache:"no-store"});
      if (!tree.ok) throw Error();
      activity.tree = await tree.json();
      activity.state = sessionStorage.getItem(sequenceKey);
      activity.persistSequence = state => sessionStorage.setItem(sequenceKey,state);
    }
    const link = new URL(activity.path,location.href);
    if (link.origin !== base.origin || !link.pathname.startsWith(base.pathname) ||
        link.pathname === location.pathname || link.username || link.password) throw Error();
    const key = "omega-lesson:"+base.pathname+id;
    let snapshot = JSON.parse(sessionStorage.getItem(key) || "{}");
    element("lesson").textContent = activity.title;
    const summary = () => [snapshot.completion || "Not attempted",snapshot.success,
      snapshot.raw ? "Score "+snapshot.raw+(snapshot.max ? " / "+snapshot.max : "") : null,
      "Interactions "+Object.keys(snapshot).filter(k=>/^cmi\.interactions\.\d+\.id$/.test(k)).length,
      "Objectives "+Object.keys(snapshot).filter(k=>/^cmi\.objectives\.\d+\.id$/.test(k)).length,
      snapshot.scaled ? "Scaled "+snapshot.scaled : null].filter(Boolean).join(" · ");
    let clearing = false;
    const runtime = lessonRuntime(snapshot, activity, data => {
      if (clearing) return;
      sessionStorage.setItem(key,JSON.stringify(data));
      snapshot = data;
      say("Saved in this tab · "+summary());
      element("report").hidden = true;
    }, request => {
      const order = Object.keys(activities);
      const index = order.indexOf(id);
      const choice = /^\{target=([^}]+)\}(choice|jump)$/.exec(request);
      const next = request==="continue" ? order[index+1] :
        request==="previous" ? order[index-1] :
        choice && order.find(k=>activities[k].identifier===choice[1]);
      if (next && next!==id) {
        history.replaceState(null,"","#"+next);
        location.reload();
      }
    });
    window.API = runtime.API;
    window.API_1484_11 = runtime.API_1484_11;
    say(summary()+" · Keep this tab open to resume.");
    element("save").onclick = () => {
      if (runtime.save() !== "true") say("Save unavailable. Check lesson initialization or browser storage.");
    };
    element("copy").onclick = async () => {
      runtime.save();
      if (!snapshot.version) return say("No saved attempt yet.");
      const result = ["Learner report for teacher review", activity.title, id, "SCORM "+snapshot.version, summary()].join("\n");
      const report = element("report");
      report.value = result;report.hidden = false;
      try {await navigator.clipboard.writeText(result);say("Paste the result into your ERP assignment for review.");}
      catch {report.focus();report.select();say("Copy the selected report into your ERP assignment.");}
    };
    element("download").onclick = () => {
      runtime.save();
      if (!snapshot.version) return say("No saved attempt yet.");
      const file = new Blob([JSON.stringify({format:1,activity:id,data:snapshot})],{type:"application/json"});
      const anchor = document.createElement("a");
      anchor.href = URL.createObjectURL(file);
      anchor.download = "lesson-"+id+".json";
      anchor.click();
      setTimeout(()=>URL.revokeObjectURL(anchor.href),30000);
      say("Store this progress file privately. It can contain answers.");
    };
    element("restore").onclick = () => element("file").click();
    element("file").onchange = async event => {
      const file = event.target.files[0];
      if (!file) return;
      event.target.value = "";
      try {
        if (file.size>8388608) throw Error();
        const state = importLesson(await file.text(),id,activity);
        if (!confirm("Replace progress in this tab with the selected file?")) return;
        sessionStorage.setItem(key,JSON.stringify(state));
        clearing = true;
        location.reload();
      } catch {say("Import failed. Check storage and select a valid file for this activity.");}
    };
    element("reset").onclick = () => {
      if (!confirm("Clear this tab’s saved attempt and restart?")) return;
      sessionStorage.removeItem(sequenceKey);sessionStorage.removeItem(key);clearing = true;location.reload();
    };
    window.addEventListener("pagehide",()=>{if (!clearing) runtime.save();});
    document.addEventListener("visibilitychange",()=>{if (!clearing && document.hidden) runtime.save();});
    element("activity").src = link.href;
  } catch {say("Could not open this activity. Check the hosted files and browser storage.");}
})();
