import assert from "node:assert/strict";
import gateway from "./baidu_netdisk_gateway.js";

const env = {
  GITHUB_CLIENT_ID: "client-id",
  GITHUB_CLIENT_SECRET: "client-secret",
  GITHUB_REDIRECT_URI: "https://gateway.test/github/callback",
  GITHUB_APP_REDIRECT_URI: "likecheng://oauth/github",
  GITHUB_APP_SLUG: "likecheng",
};

const state = "1234567890abcdef";

const callback = await gateway.fetch(
  new Request(
    `https://gateway.test/github/callback?code=code&state=${state}`
  ),
  env
);
const callbackHtml = await callback.text();
assert.equal(callback.status, 200);
assert.match(callbackHtml, /正在返回梨课程/);
assert.match(callbackHtml, /likecheng:\/\/oauth\/github\?code=code/);
assert.match(callbackHtml, /setTimeout/);
assert.equal(
  callback.headers.get("cache-control"),
  "no-store"
);
assert.match(
  callback.headers.get("content-security-policy"),
  /frame-ancestors 'none'/
);

const setup = await gateway.fetch(
  new Request(
    "https://gateway.test/github/setup?installation_id=42&setup_action=install"
  ),
  env
);
const setupHtml = await setup.text();
assert.equal(setup.status, 200);
assert.match(setupHtml, /正在返回梨课程刷新私有仓库列表/);
assert.match(setupHtml, /setup=1/);
assert.match(setupHtml, /installation_id=42/);

const invalid = await gateway.fetch(
  new Request("https://gateway.test/github/callback?code=code"),
  env
);
const invalidHtml = await invalid.text();
assert.equal(invalid.status, 400);
assert.match(invalidHtml, /授权信息不完整/);
assert.match(invalidHtml, /error=invalid_callback/);
assert.doesNotMatch(invalidHtml, /missing code or state/);

const status = await gateway.fetch(
  new Request("https://gateway.test/", {
    headers: { Accept: "text/html" },
  }),
  env
);
const statusHtml = await status.text();
assert.equal(status.status, 200);
assert.match(statusHtml, /梨课程服务正常/);
assert.doesNotMatch(statusHtml, /Operational/);

console.log("gateway UI tests passed");
