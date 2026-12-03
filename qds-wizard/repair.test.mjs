import test from 'node:test';
import assert from 'node:assert/strict';
import { EventEmitter } from 'node:events';
import { CATALOG, buildPlan, validateWindowsPath } from './core.mjs';
import { createWizardService, suggestedDefaults } from './service.mjs';
import { detectSelected, probe } from './detect.mjs';
import { apply } from './index.js';
const absent = ids => ({ source: 'simulated', collectedAt: 'fixture', warnings: [], inventory: ids.map(id => ({ id, status: 'not-found', instances: [] })) });
const deferred = () => { let resolve, reject; const promise = new Promise((a,b) => {resolve=a;reject=b;}); return {promise,resolve,reject}; };
const fsEmpty = { processPathFromHostPath: p => p, lstat: async p => /^[A-Z]:\\$/i.test(p) ? {type:'directory'} : undefined };
const draft = (id='node') => ({cachePath:'C:\\Users\\Fixture\\Cache',components:[{id,action:'install',version:'stable',installPath:'C:\\Users\\Fixture\\Tools\\'+id}]});
const defaults = suggestedDefaults({LOCALAPPDATA:'C:\\Users\\Fixture\\AppData\\Local'});
test('默认目录只来自已验证的用户环境，不创建目录或猜盘符', () => {
  assert.equal(defaults.available,true); assert.equal(defaults.createsDirectories,false);
  assert.equal(suggestedDefaults({}).available,false);
  assert.equal(suggestedDefaults({LOCALAPPDATA:'C:\\Windows'}).available,false);
  assert.equal(suggestedDefaults({USERPROFILE:'C:\\Users\\Fixture'}).available,true);
});
for(const item of CATALOG.components) test('默认建议可以生成非执行计划：'+item.id, () => {
  const row=defaults.components[item.id]; assert.equal(validateWindowsPath(row.installPath).valid,true);
  const p=buildPlan({cachePath:defaults.cachePath,components:[{id:item.id,action:'install',...row}]},absent([item.id]).inventory);
  assert.equal(p.valid,true);assert.equal(p.executable,false);assert.deepEqual(p.commands,[]);
  assert.equal(p.operations[0].requiresVersionResolution,true);assert.equal(p.operations[0].targetVersionVerified,false);
});
test('完整45项 schema、唯一性及1-12数量与检测一致', () => {
  let tool;apply({fs:fsEmpty,provide(){},effect(){},commands:{register(){}},tools:{register:t=>tool=t}});
  const schema=tool.parameters.properties.components;
  assert.deepEqual(schema.items.enum,CATALOG.components.map(c=>c.id));assert.equal(schema.minItems,1);assert.equal(schema.maxItems,12);assert.equal(schema.uniqueItems,true);
});
for(const ids of [[],['node','node'],Array(13).fill('node'),['bogus'],[null]]) test('非法检测选择零查询：'+JSON.stringify(ids), async () => {
  let visits=0;await assert.rejects(detectSelected(ids,{lstat:async()=>{visits++}}, {platform:'win32',env:{}}),/1-12/);assert.equal(visits,0);
});
test('旧检测完成不覆盖新成功快照',async()=>{
  const wait=deferred(),s=createWizardService(fsEmpty,{detect:ids=>ids[0]==='node'?wait.promise:Promise.resolve(absent(ids))});
  const old=s.run('S',{action:'detect',components:['node']});await s.run('S',{action:'detect',components:['git']});wait.resolve(absent(['node']));assert.equal((await old).superseded,true);
  assert.equal((await s.run('S',{action:'plan',draft:draft('git')})).valid,true);
});
test('新检测失败后旧结果不能复活失效快照',async()=>{
  const wait=deferred(),s=createWizardService(fsEmpty,{detect:ids=>ids[0]==='node'?wait.promise:Promise.reject(Error('failed'))});
  const old=s.run('S',{action:'detect',components:['node']});await assert.rejects(s.run('S',{action:'detect',components:['git']}));wait.resolve(absent(['node']));await old;
  await assert.rejects(s.run('S',{action:'plan',draft:draft()}),/missing/);
});
for(const change of ['expire','redetect','dispose','abort']) test('异步查盘之后重新验权：'+change,async()=>{
  const wait=deferred();let clock=0;const s=createWizardService({processPathFromHostPath:p=>p,lstat:()=>wait.promise},{detect:async ids=>absent(ids),now:()=>clock});
  await s.run('S',{action:'detect',components:['node']});const controller=new AbortController();const plan=s.run('S',{action:'plan',draft:draft()},controller.signal);
  if(change==='expire')clock=600001;if(change==='redetect')await s.run('S',{action:'detect',components:['git']});if(change==='dispose')s.dispose();if(change==='abort')controller.abort();wait.resolve({type:'directory'});
  await assert.rejects(plan,/older|changed|cancelled|disposed/i);
});
test('取消检测不能生成可规划快照',async()=>{
  const wait=deferred(),c=new AbortController(),s=createWizardService(fsEmpty,{detect:()=>wait.promise});const result=s.run('S',{action:'detect',components:['node']},c.signal);c.abort();wait.resolve(absent(['node']));await assert.rejects(result,/cancelled/);await assert.rejects(s.run('S',{action:'plan',draft:draft()}),/missing/);
});
const javaRoot='C:\\Program Files\\Java\\jdk';
test('已验证系统目录JDK可只读复用，但不能写入同目录或授权删除',()=>{
  const inv=[{id:'java',status:'found',instances:[{path:javaRoot,version:'21.0.4',developmentReady:true,scope:'system',isReparsePoint:false}]}];
  const p=buildPlan({components:[{id:'java',action:'reuse',instancePath:javaRoot}]},inv);assert.equal(p.valid,true);assert.equal(p.executable,false);
  assert.equal(buildPlan({cachePath:'C:\\Cache',components:[{id:'java',action:'install',version:'25',installPath:javaRoot}]},inv).valid,false);
  const remove=buildPlan({components:[{id:'java',action:'remove',instancePath:javaRoot,deleteDirectory:true}]},inv);assert.equal(remove.executable,false);assert.equal(remove.removalPreviews[0].directoryDeletion.allowed,false);
});
const fakeFs = files => ({processPathFromHostPath:p=>p,lstat:async p=>files[p]??(!/\.exe$/i.test(p)?{type:'directory'}:undefined)});
for(const variant of ['jre','matching','mismatch','compiler-error']) test('JDK证据必须运行时+编译器同版本：'+variant,async()=>{
  const files={'C:\\JDK\\bin\\java.exe':{type:'file'}};if(variant!=='jre')files['C:\\JDK\\bin\\javac.exe']={type:'file'};
  const detected=await detectSelected(['java'],fakeFs(files),{platform:'win32',env:{Path:'C:\\JDK\\bin'},probeVersions:true,trustExecutable:async()=>({trusted:true,basis:'isolated-test-fixture'}),probe:async file=>({version:file.endsWith('javac.exe')&&variant==='mismatch'?'17.0.12':'21.0.4',status:variant==='compiler-error'&&file.endsWith('javac.exe')?'nonzero-exit':'executed',processStarted:true,exitStatus:variant==='compiler-error'&&file.endsWith('javac.exe')?1:0})});
  const instance=detected.inventory[0].instances[0];assert.equal(instance.developmentReady,variant==='matching');
  assert.equal(buildPlan({components:[{id:'java',action:'reuse',instancePath:instance.path}]},detected.inventory).valid,variant==='matching');
});
for(const variant of ['not-started','nonzero','timeout','success','unparsed','cancelled']) test('探测事件区分尝试/启动/退出/解析：'+variant,async()=>{
  const r=await probe('C:\\Fixture\\node.exe',1,{execFile:(_file,_args,opts,cb)=>{
    assert.equal(opts.shell,false);assert.equal(opts.windowsHide,true);
    const child=new EventEmitter();queueMicrotask(()=>{
      if(variant==='not-started'){child.emit('error',Object.assign(Error('missing'),{code:'ENOENT'}));return;}
      child.emit('spawn');const error=variant==='nonzero'?Object.assign(Error('exit'),{code:2}):variant==='timeout'?Object.assign(Error('timeout'),{killed:true}):variant==='cancelled'?Object.assign(Error('abort'),{name:'AbortError'}):null;
      cb(error,variant==='unparsed'?'hello':'v24.0.0','');
    });return child;
  }});
  assert.equal(r.probeAttempted,true);assert.equal(r.processStarted,variant!=='not-started');
  assert.equal(r.versionParsed,!['not-started','unparsed'].includes(variant));
  assert.equal(r.status,({ 'not-started':'failed-to-start',nonzero:'nonzero-exit',timeout:'timeout',success:'executed',unparsed:'unparsed',cancelled:'cancelled' })[variant]);
});
test('不支持的批处理探测不会启动进程',async()=>{const r=await probe('C:\\Tools\\mvn.cmd',1,{execFile:()=>{throw Error('must not launch')}});assert.equal(r.processStarted,false);assert.equal(r.probeAttempted,false);});
