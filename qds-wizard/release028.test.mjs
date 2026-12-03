import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {smokeInstalledPackage} from './smoke-installed.mjs';
const read=p=>readFileSync(new URL(p,import.meta.url),'utf8');
test('R28-01 published runtime smoke uses real entry, 45 plans, simulated host only',async()=>{
 const r=await smokeInstalledPackage();assert.equal(r.total,9);assert(r.results.every(x=>x.passed));assert.equal(r.version,'0.3.0-alpha.7');assert.equal(r.plans,45);assert.equal(r.executionAvailable,false);assert.equal(r.realHostVerified,false);assert.equal(r.browserUiVerified,false);
});
test('R28-02 published smoke is repeatable after disposal',async()=>{assert.equal((await smokeInstalledPackage()).packageSmokePassed,true);});
test('R28-03 distribution includes self-contained smoke, not source tests [static]',()=>{
 const p=JSON.parse(read('./package.json'));assert(p.files.includes('smoke-installed.mjs'));assert.equal(p.scripts['test:installed'],'node smoke-installed.mjs');assert(!p.files.some(x=>/test\.mjs$/.test(x)));
});
test('R28-04 launcher declares private exit protocol, raw zero is not success [static]',()=>{
 const s=read('../launcher/Program.cs');assert(s.includes('info.EnvironmentVariables["QDS_LAUNCHER_PROTOCOL"] = "qds-result-v1"'));assert(s.includes('childCode >= 22800 && childCode <= 22803'));assert(s.includes('return childCode == 0 ? 2 : childCode;'));assert(s.includes('[NOT_APPLIED]'));assert(s.includes('[ATTENTION]'));assert(!s.includes('[BLOCKED/FAIL]'));
});
test('R28-05 PS exit protocol is opt-in and keeps persistent exclusive lock [static]',()=>{
 const s=read('../launcher/qds-install.ps1');assert(s.includes("$env:QDS_LAUNCHER_PROTOCOL -eq 'qds-result-v1'"));assert(s.includes('exit (22800 + [int]$resultCode)'));assert(s.includes('exit ([int]$resultCode)'));assert(s.includes('[IO.FileShare]::None'));assert(s.includes('$lock.Dispose()'));assert(!s.includes('Remove-Item -LiteralPath $lockPath'));
});
test('R28-06 backup message and safe cleanup guide explain retained state [static]',()=>{
 assert(read('../launcher/qds-install.ps1').includes('本次备份保留（未自动删除）'));const s=read('../launcher/状态与备份清理说明.md');for(const t of ['transactions','backups','receipts','locks','不自动删除','联接点','明确放弃']) assert(s.includes(t),t);
});
test('R28-07 checksum sidecar is outside ZIP and not source authentication [static]',()=>{
 const s=read('../START-HERE.md');assert(s.includes('ZIP旁单独交付'));assert(s.includes('不在ZIP内部'));assert(s.includes('不能单独认证来源'));
});
test('R28-08 target/source/history documentation has explicit evidence limits [static]',()=>{
 const s=read('../launcher/README.md');for(const t of ['~/.agents/skills/quick-dev-setup','~/.codex/skills','加载优先级必须','不是永久恢复地址','不证明宿主已加载']) assert(s.includes(t),t);
});
test('R28-09 explicit pack whitelist contains new user documents [static]',()=>{
 const s=read('../launcher/package.ps1');assert(s.includes('状态与备份清理说明.md'));assert(s.includes('真实环境验收操作清单.md'));
});
test('R28-10 manual acceptance stays separate from engineering checks [static]',()=>{
 const s=read('../真实环境验收操作清单.md');for(const t of ['0.2.7','Harness','Windows','签名','NOT_RUN']) assert(s.includes(t),t);const p=JSON.parse(read('../发布状态.json'));assert.equal(p.releaseApproved,false);assert.equal(p.executionAvailable,false);for(const id of ['HOST','WINDOWS_E2E']) assert.equal(p.gates.find(g=>g.id===id).status,'NOT_RUN');assert.equal(p.gates.find(g=>g.id==='SIGNATURE_POLICY').status,'BLOCKED');
});
