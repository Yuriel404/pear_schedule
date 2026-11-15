const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
  "Cache-Control": "no-store",
};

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
    },
  });
}

function renderOAuthCallbackHtml(code, state) {
  const stateQuery = state ? `&state=${encodeURIComponent(state)}` : "";
  const appDeepLink =
    `likecheng://oauth/baidu?code=${encodeURIComponent(code)}${stateQuery}`;
  return `<!DOCTYPE html>
<html lang="zh-CN">
<head>
  <meta charset="UTF-8">
  <meta name="viewport" content="width=device-width, initial-scale=1.0">
  <title>授权成功 - 正在返回梨课程</title>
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
    <h1>百度网盘授权成功</h1>
    <p>正在返回梨课程完成连接。如果没有自动跳转，请点击下方按钮。</p>
    <a href="${appDeepLink}">返回梨课程</a>
  </main>
  <script>setTimeout(() => { window.location.href = ${JSON.stringify(appDeepLink)}; }, 250);</script>
</body>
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
    main { background: #1f2937; border: 1px solid #374151; padding: 32px 26px; border-radius: 16px; max-width: 380px; width: 100%; }
    .status { color: #34d399; font-size: 13px; font-weight: 600; margin-bottom: 12px; }
    h1 { margin: 0 0 10px; font-size: 22px; }
    p { color: #9ca3af; font-size: 14px; line-height: 1.6; margin: 0; }
  </style>
</head>
<body>
  <main>
    <div class="status">Operational</div>
    <h1>梨课程 · 百度网盘授权网关</h1>
    <p>此节点仅负责 OAuth 授权跳转和令牌交换，不保存用户网盘文件、访问令牌或刷新令牌。</p>
  </main>
</body>
</html>`;
}

function gatewayConfigured(env) {
  return Boolean(
    env.BAIDU_CLIENT_ID &&
    env.BAIDU_CLIENT_SECRET &&
    env.BAIDU_REDIRECT_URI &&
    env.BAIDU_APP_NAME
  );
}

function authorizationUrl(requestUrl, env) {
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

export default {
  async fetch(request, env) {
    if (request.method === "OPTIONS") {
      return new Response(null, { status: 204, headers: CORS_HEADERS });
    }

    const requestUrl = new URL(request.url);

    if (request.method === "GET") {
      if (!gatewayConfigured(env)) {
        return jsonResponse(
          { success: false, error: "Server configuration missing" },
          500
        );
      }

      const action = requestUrl.searchParams.get("action") || "";
      if (action === "config") {
        return jsonResponse({
          success: true,
          app_name: env.BAIDU_APP_NAME,
          scope: "basic,netdisk",
        });
      }
      if (action === "authorize") {
        return Response.redirect(authorizationUrl(requestUrl, env), 302);
      }

      const code = requestUrl.searchParams.get("code");
      if (code) {
        return htmlResponse(
          renderOAuthCallbackHtml(
            code,
            requestUrl.searchParams.get("state") || ""
          )
        );
      }

      const accept = request.headers.get("Accept") || "";
      if (accept.includes("text/html")) {
        return htmlResponse(renderStatusHtml());
      }
      return jsonResponse({
        service: "LiKeCheng Baidu Netdisk OAuth Gateway",
        status: "operational",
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

    if (!gatewayConfigured(env)) {
      return jsonResponse(
        { success: false, error: "Server configuration missing" },
        500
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

    const { code, grant_type = "authorization_code", refresh_token } = body;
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

    const controller = new AbortController();
    const timeoutId = setTimeout(() => controller.abort(), 8000);
    try {
      const baiduResponse = await fetch(
        "https://openapi.baidu.com/oauth/2.0/token",
        {
          method: "POST",
          headers: {
            "Content-Type": "application/x-www-form-urlencoded",
          },
          body: params.toString(),
          signal: controller.signal,
        }
      );
      const tokenData = await baiduResponse.json();
      if (!baiduResponse.ok || tokenData.error) {
        return jsonResponse(
          {
            success: false,
            error:
              tokenData.error_description ||
              tokenData.error ||
              "Baidu OAuth failed",
          },
          400
        );
      }
      return jsonResponse({
        success: true,
        access_token: tokenData.access_token,
        refresh_token: tokenData.refresh_token,
        expires_in: tokenData.expires_in,
        scope: tokenData.scope || "",
      });
    } catch (error) {
      const timeout = error?.name === "AbortError";
      return jsonResponse(
        {
          success: false,
          error: timeout ? "Baidu API request timeout" : String(error),
        },
        timeout ? 504 : 502
      );
    } finally {
      clearTimeout(timeoutId);
    }
  },
};
