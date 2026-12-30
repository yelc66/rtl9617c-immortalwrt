/^assert.ok(acl.*includes('\(check_update\|upgrade_status\|upgrade_app\)')/s/assert.ok(/assert.ok(!/
s/^assert.equal((await app.checkUpdate().*/assert.equal(app.checkUpdate, undefined);/
s/^assert.equal((await app.upgradeStatus().*/assert.equal(app.upgradeApp, undefined);/
s/warningBox, updateBox/warningBox/g
/^assert.equal(updateBox.hidden, true);/d
s/'open_dashboard', 'check_update'/'open_dashboard'/
/^await checkUpdateAction.onclick();/,/^console.log('PASS LuCI update check/c\assert.equal(checkUpdateAction, undefined);
/^upgradeState = { state: 'running', phase: 'installing' };/,/^console.log('PASS modern upgrade/c\assert.equal(app.upgradeStatus, undefined);
s/renderedClassic.length, 3/renderedClassic.length, 2/
/^Date.now = realNow;/d
