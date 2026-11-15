const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
  "Cache-Control": "no-store",
};

const BAIDU_TOKEN_URL = "https://openapi.baidu.com/oauth/2.0/token";
const GITHUB_AUTHORIZE_URL = "https://github.com/login/oauth/authorize";
const GITHUB_TOKEN_URL = "https://github.com/login/oauth/access_token";
const DEFAULT_GITHUB_APP_REDIRECT_URI = "likecheng://oauth/github";

function jsonResponse(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data), {
    status,
    headers: {
      ...CORS_HEADERS,
      ...extraHeaders,
      "Content-Type": "application/json; charset=utf-8",
    },
  });
}

function htmlResponse(html, status = 200) {
  return new Response(html, {
    status,
    headers: {
      ...CORS_HEADERS,
      "Content-Type": "text/html; charset=utf-8",
      "Referrer-Policy": "no-referrer",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

function escapeHtml(value) {
  return String(value)
    .replaceAll("&", "&amp;")
    .replaceAll("<", "&lt;")
    .replaceAll(">", "&gt;")
    .replaceAll('"', "&quot;")
    .replaceAll("'", "&#39;");
}

function renderOAuthCallbackHtml({
  title,
  code,
  state,
  appRedirectUri,
}) {
  const query = new URLSearchParams({ code });
  if (state) query.set("state", state);
  return renderAppCallbackHtml({ title, query, appRedirectUri });
}

function renderAppCallbackHtml({ title, query, appRedirectUri }) {
  const separator = appRedirectUri.includes("?") ? "&" : "?";
  const appDeepLink = `${appRedirectUri}${separator}${query.toString()}`;
  return `<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>${escapeHtml(title)} - 正在返回梨课程</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; display: flex; align-items: center; justify-content: center; min-height: 100vh; margin: 0; background: #f7f8fa; color: #1f2937; padding: 20px; box-sizing: border-box; }
    main { background: #fff; padding: 32px 24px; border-radius: 16px; max-width: 340px; width: 100%; text-align: center; box-shadow: 0 4px 20px rgba(15, 23, 42, .08); }
    h1 { margin: 0 0 10px; font-size: 20px; }
    p { color: #64748b; font-size: 14px; line-height: 1.6; margin: 0 0 22px; }
    a { display: inline-block; background: #5b4b8a; color: #fff; text-decoration: none; padding: 11px 20px; border-radius: 10px; font-weight: 600; }
  </style>
</head>
<body>
  <main>
    <h1>${escapeHtml(title)}</h1>
    <p>正在返回梨课程完成连接。如果没有自动跳转，请点击下方按钮。</p>
    <a href="${escapeHtml(appDeepLink)}">返回梨课程</a>
  </main>
  <script>setTimeout(() => { window.location.href = ${JSON.stringify(
    appDeepLink
  )}; }, 250);</script>
</body>
</html>`;
}

function renderCallbackErrorHtml(message) {
  return `<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>授权失败 - 梨课程</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; display: flex; align-items: center; justify-content: center; min-height: 100vh; margin: 0; background: #f7f8fa; color: #1f2937; padding: 20px; box-sizing: border-box; }
    main { background: #fff; padding: 32px 24px; border-radius: 16px; max-width: 360px; width: 100%; box-sizing: border-box; box-shadow: 0 4px 20px rgba(15, 23, 42, .08); }
    h1 { margin: 0 0 10px; font-size: 20px; }
    p { color: #64748b; font-size: 14px; line-height: 1.6; margin: 0; overflow-wrap: anywhere; }
  </style>
</head>
<body><main><h1>授权失败</h1><p>${escapeHtml(message)}</p></main></body>
</html>`;
}

function renderStatusHtml() {
  return `<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>LiKeCheng OAuth Gateway</title>
  <style>
    body { font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif; display: flex; align-items: center; justify-content: center; min-height: 100vh; margin: 0; background: #111827; color: #f9fafb; padding: 20px; box-sizing: border-box; }
    main { background: #1f2937; border: 1px solid #374151; padding: 32px 26px; border-radius: 16px; max-width: 420px; width: 100%; }
    .status { color: #34d399; font-size: 13px; font-weight: 600; margin-bottom: 12px; }
    h1 { margin: 0 0 10px; font-size: 22px; }
    p { color: #9ca3af; font-size: 14px; line-height: 1.6; margin: 0; }
  </style>
</head>
<body>
  <main>
    <div class="status">Operational</div>
    <h1>梨课程 · OAuth 授权网关</h1>
    <p>此节点仅负责百度网盘与 GitHub OAuth 授权跳转和令牌交换，不保存用户文件、访问令牌或刷新令牌。</p>
  </main>
</body>
</html>`;
}

function baiduConfigured(env) {
  return Boolean(
    env.BAIDU_CLIENT_ID &&
      env.BAIDU_CLIENT_SECRET &&
      env.BAIDU_REDIRECT_URI &&
      env.BAIDU_APP_NAME
  );
}

function githubConfigured(env) {
  return Boolean(
    env.GITHUB_CLIENT_ID &&
      env.GITHUB_CLIENT_SECRET &&
      validHttpsUrl(env.GITHUB_REDIRECT_URI) &&
      validAppRedirectUri(env.GITHUB_APP_REDIRECT_URI)
  );
}

function githubRedirectUri(env) {
  return (env.GITHUB_REDIRECT_URI || "").trim();
}

function githubAppRedirectUri(env) {
  return (env.GITHUB_APP_REDIRECT_URI || DEFAULT_GITHUB_APP_REDIRECT_URI).trim();
}

function githubInstallUrl(env) {
  const slug = (env.GITHUB_APP_SLUG || "").trim();
  if (!/^[A-Za-z0-9-]+$/.test(slug)) return "";
  return `https://github.com/apps/${slug}/installations/new`;
}

function validState(value) {
  return typeof value === "string" && /^[A-Za-z0-9._~-]{16,256}$/.test(value);
}

function validCodeChallenge(value) {
  return typeof value === "string" && /^[A-Za-z0-9_-]{43,128}$/.test(value);
}

function validCodeVerifier(value) {
  return typeof value === "string" && /^[A-Za-z0-9._~-]{43,128}$/.test(value);
}

function validHttpsUrl(value) {
  try {
    return new URL(value).protocol === "https:";
  } catch {
    return false;
  }
}

function validAppRedirectUri(value) {
  const raw = (value || DEFAULT_GITHUB_APP_REDIRECT_URI).trim();
  try {
    const uri = new URL(raw);
    return uri.protocol === "likecheng:" && uri.hostname === "oauth";
  } catch {
    return false;
  }
}

function normalizeError(value, fallback) {
  const text = typeof value === "string" ? value.trim() : "";
  return text || fallback;
}

function baiduAuthorizationUrl(requestUrl, env) {
  const state = requestUrl.searchParams.get("state") || "";
  const authorize = new URL("https://openapi.baidu.com/oauth/2.0/authorize");
  authorize.searchParams.set("response_type", "code");
  authorize.searchParams.set("client_id", env.BAIDU_CLIENT_ID);
  authorize.searchParams.set("redirect_uri", env.BAIDU_REDIRECT_URI);
  authorize.searchParams.set("scope", "basic,netdisk");
  authorize.searchParams.set("display", "mobile");
  if (state) authorize.searchParams.set("state", state);
  return authorize.toString();
}

function githubAuthorizationUrl(requestUrl, env) {
  const state = requestUrl.searchParams.get("state") || "";
  const codeChallenge =
    requestUrl.searchParams.get("code_challenge") || "";
  if (!validState(state)) {
    throw new Error("Invalid or missing state");
  }
  if (!validCodeChallenge(codeChallenge)) {
    throw new Error("Invalid or missing code_challenge");
  }
  const authorize = new URL(GITHUB_AUTHORIZE_URL);
  authorize.searchParams.set("client_id", env.GITHUB_CLIENT_ID);
  authorize.searchParams.set("redirect_uri", githubRedirectUri(env));
  authorize.searchParams.set("state", state);
  authorize.searchParams.set("scope", "offline_access");
  authorize.searchParams.set("code_challenge", codeChallenge);
  authorize.searchParams.set("code_challenge_method", "S256");
  authorize.searchParams.set("prompt", "select_account");
  return authorize.toString();
}

async function fetchJson(url, options, timeoutMessage) {
  const controller = new AbortController();
  const timeoutId = setTimeout(() => controller.abort(), 8000);
  try {
    const response = await fetch(url, {
      ...options,
      signal: controller.signal,
    });
    const text = await response.text();
    let data;
    try {
      data = text ? JSON.parse(text) : {};
    } catch {
      throw new Error("OAuth provider returned invalid JSON");
    }
    return { response, data };
  } catch (error) {
    if (error?.name === "AbortError") {
      throw new Error(timeoutMessage);
    }
    throw error;
  } finally {
    clearTimeout(timeoutId);
  }
}

async function exchangeBaiduToken(body, env) {
  const {
    code,
    grant_type = "authorization_code",
    refresh_token,
  } = body;
  const params = new URLSearchParams();
  params.set("client_id", env.BAIDU_CLIENT_ID);
  params.set("client_secret", env.BAIDU_CLIENT_SECRET);

  if (grant_type === "refresh_token") {
    if (!refresh_token) {
      return jsonResponse(
        { success: false, error: "Missing refresh_token" },
        400
      );
    }
    params.set("grant_type", "refresh_token");
    params.set("refresh_token", refresh_token);
  } else if (grant_type === "authorization_code") {
    if (!code) {
      return jsonResponse(
        { success: false, error: "Missing authorization code" },
        400
      );
    }
    params.set("grant_type", "authorization_code");
    params.set("code", code);
    params.set("redirect_uri", env.BAIDU_REDIRECT_URI);
  } else {
    return jsonResponse(
      { success: false, error: "Unsupported grant_type" },
      400
    );
  }

  try {
    const { response, data } = await fetchJson(
      BAIDU_TOKEN_URL,
      {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: params.toString(),
      },
      "Baidu API request timeout"
    );
    if (!response.ok || data.error) {
      return jsonResponse(
        {
          success: false,
          error:
            data.error_description ||
            data.error ||
            "Baidu OAuth failed",
        },
        400
      );
    }
    return jsonResponse({
      success: true,
      access_token: data.access_token,
      refresh_token: data.refresh_token,
      expires_in: data.expires_in,
      scope: data.scope || "",
    });
  } catch (error) {
    return jsonResponse(
      { success: false, error: String(error?.message || error) },
      502
    );
  }
}

async function exchangeGithubToken(body, env) {
  const {
    code,
    grant_type = "authorization_code",
    refresh_token,
    code_verifier,
  } = body;
  if (!githubConfigured(env)) {
    return jsonResponse(
      { success: false, error: "GitHub server configuration missing" },
      500
    );
  }
  const params = new URLSearchParams();
  params.set("client_id", env.GITHUB_CLIENT_ID);
  params.set("client_secret", env.GITHUB_CLIENT_SECRET);

  if (grant_type === "refresh_token") {
    if (!refresh_token) {
      return jsonResponse(
        { success: false, error: "Missing refresh_token" },
        400
      );
    }
    params.set("grant_type", "refresh_token");
    params.set("refresh_token", refresh_token);
  } else if (grant_type === "authorization_code") {
    if (!code) {
      return jsonResponse(
        { success: false, error: "Missing authorization code" },
        400
      );
    }
    if (!validCodeVerifier(code_verifier)) {
      return jsonResponse(
        { success: false, error: "Invalid or missing code_verifier" },
        400
      );
    }
    params.set("grant_type", "authorization_code");
    params.set("code", code);
    params.set("code_verifier", code_verifier);
    params.set("redirect_uri", env.GITHUB_REDIRECT_URI || "");
  } else {
    return jsonResponse(
      { success: false, error: "Unsupported grant_type" },
      400
    );
  }

  try {
    const { response, data } = await fetchJson(
      GITHUB_TOKEN_URL,
      {
        method: "POST",
        headers: {
          Accept: "application/json",
          "Content-Type": "application/x-www-form-urlencoded",
          "User-Agent": "LiKeCheng-OAuth-Gateway",
        },
        body: params.toString(),
      },
      "GitHub API request timeout"
    );
    if (!response.ok || data.error) {
      return jsonResponse(
        {
          success: false,
          error: normalizeError(
            data.error_description || data.error,
            "GitHub OAuth failed"
          ),
        },
        400
      );
    }
    return jsonResponse({
      success: true,
      access_token: data.access_token,
      refresh_token: data.refresh_token,
      expires_in: data.expires_in,
      refresh_token_expires_in: data.refresh_token_expires_in,
      token_type: data.token_type,
      scope: data.scope || "",
    });
  } catch (error) {
    return jsonResponse(
      { success: false, error: String(error?.message || error) },
      502
    );
  }
}

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const requestUrl = new URL(request.url);
    const path = requestUrl.pathname.replace(/\/+$/, "") || "/";

    if (request.method === "GET") {
      if (path === "/github/authorize") {
        if (!githubConfigured(env)) {
          return jsonResponse(
            { success: false, error: "GitHub server configuration missing" },
            500
          );
        }
        try {
          return Response.redirect(githubAuthorizationUrl(requestUrl, env), 302);
        } catch (error) {
          return jsonResponse(
            { success: false, error: String(error?.message || error) },
            400
          );
        }
      }

      if (path === "/github/callback") {
        if (!githubConfigured(env)) {
          return htmlResponse(
            renderCallbackErrorHtml("GitHub server configuration missing"),
            500
          );
        }
        const error = requestUrl.searchParams.get("error");
        if (error) {
          return htmlResponse(
            renderCallbackErrorHtml(
              normalizeError(
                requestUrl.searchParams.get("error_description"),
                error
              )
            ),
            400
          );
        }
        const code = requestUrl.searchParams.get("code") || "";
        const state = requestUrl.searchParams.get("state") || "";
        if (!code || !validState(state)) {
          return htmlResponse(
            renderCallbackErrorHtml("GitHub callback is missing code or state"),
            400
          );
        }
        return htmlResponse(
          renderOAuthCallbackHtml({
            title: "GitHub 授权成功",
            code,
            state,
            appRedirectUri: githubAppRedirectUri(env),
          })
        );
      }

      if (path === "/github/setup") {
        if (!githubConfigured(env)) {
          return htmlResponse(
            renderCallbackErrorHtml("GitHub server configuration missing"),
            500
          );
        }
        const query = new URLSearchParams({ setup: "1" });
        const installationId =
          requestUrl.searchParams.get("installation_id") || "";
        const setupAction = requestUrl.searchParams.get("setup_action") || "";
        if (installationId) query.set("installation_id", installationId);
        if (setupAction) query.set("setup_action", setupAction);
        return htmlResponse(
          renderAppCallbackHtml({
            title: "GitHub App 安装完成",
            query,
            appRedirectUri: githubAppRedirectUri(env),
          })
        );
      }

      const action = requestUrl.searchParams.get("action") || "";
      if (action === "github_authorize") {
        if (!githubConfigured(env)) {
          return jsonResponse(
            { success: false, error: "GitHub server configuration missing" },
            500
          );
        }
        try {
          return Response.redirect(githubAuthorizationUrl(requestUrl, env), 302);
        } catch (error) {
          return jsonResponse(
            { success: false, error: String(error?.message || error) },
            400
          );
        }
      }
      if (action === "github_config") {
        return jsonResponse({
          success: githubConfigured(env),
          provider: "github",
          configured: githubConfigured(env),
          app_redirect_uri: githubAppRedirectUri(env),
          install_url: githubInstallUrl(env),
        }, githubConfigured(env) ? 200 : 500);
      }

      if (action === "config") {
        if (!baiduConfigured(env)) {
          return jsonResponse(
            { success: false, error: "Server configuration missing" },
            500
          );
        }
        return jsonResponse({
          success: true,
          app_name: env.BAIDU_APP_NAME,
          scope: "basic,netdisk",
        });
      }
      if (action === "authorize") {
        if (!baiduConfigured(env)) {
          return jsonResponse(
            { success: false, error: "Server configuration missing" },
            500
          );
        }
        return Response.redirect(baiduAuthorizationUrl(requestUrl, env), 302);
      }

      const code = requestUrl.searchParams.get("code");
      if (code) {
        if (!baiduConfigured(env)) {
          return htmlResponse(
            renderCallbackErrorHtml("Baidu server configuration missing"),
            500
          );
        }
        return htmlResponse(
          renderOAuthCallbackHtml({
            title: "百度网盘授权成功",
            code,
            state: requestUrl.searchParams.get("state") || "",
            appRedirectUri: "likecheng://oauth/baidu",
          })
        );
      }

      const accept = request.headers.get("Accept") || "";
      if (accept.includes("text/html")) {
        return htmlResponse(renderStatusHtml());
      }
      return jsonResponse({
        service: "LiKeCheng OAuth Gateway",
        status: "operational",
        providers: ["baidu", "github"],
        privacy: "stateless-token-exchange",
      });
    }

    if (request.method !== "POST") {
      return jsonResponse(
        { success: false, error: `Method ${request.method} not allowed` },
        405,
        { Allow: "GET, POST, OPTIONS" }
      );
    }

    let body;
    try {
      body = await request.json();
    } catch {
      return jsonResponse(
        { success: false, error: "Invalid JSON payload" },
        400
      );
    }

    const provider = String(body.provider || "baidu").toLowerCase();
    if (provider === "github") {
      return exchangeGithubToken(body, env);
    }
    if (provider === "baidu") {
      if (!baiduConfigured(env)) {
        return jsonResponse(
          { success: false, error: "Server configuration missing" },
          500
        );
      }
      return exchangeBaiduToken(body, env);
    }
    return jsonResponse(
      { success: false, error: `Unsupported provider: ${provider}` },
      400
    );
  },
};
