'use strict';

/**
 * sdenv 默认补环境里的 navigator.userAgent 是 Mac Chrome 131。
 * 请求 UA 必须与它一致，否则瑞数会把请求当成换了环境而拒绝。
 */
const SDENV_UA =
  'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

module.exports = { SDENV_UA };
