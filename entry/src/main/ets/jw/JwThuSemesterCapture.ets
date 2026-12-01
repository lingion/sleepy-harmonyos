/**
 * JwThuSemesterCapture - Android ui/screen/imports/JwThuSemesterCapture.kt JS 真源逐字节同源移植。
 * 三重闸: 反引号与模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const LIVE_HTML_JS: string =
  "\n" +
  "(function() {\n" +
  "  var doc = win.document;\n" +
  "  var root = doc.documentElement.cloneNode(true);\n" +
  "  var live = doc.querySelectorAll('[name=p_xnxq]');\n" +
  "  var saved = root.querySelectorAll('[name=p_xnxq]');\n" +
  "  for (var i = 0; i < live.length; i++) {\n" +
  "    if (!saved[i]) throw new Error('semester snapshot mismatch');\n" +
  "    if (String(live[i].tagName).toLowerCase() === 'select') {\n" +
  "      for (var j = 0; j < live[i].options.length; j++) {\n" +
  "        if (live[i].options[j].selected) saved[i].options[j].setAttribute('selected', 'selected');\n" +
  "        else saved[i].options[j].removeAttribute('selected');\n" +
  "      }\n" +
  "    } else saved[i].setAttribute('value', String(live[i].value || ''));\n" +
  "  }\n" +
  "  return root.outerHTML;\n" +
  "})()\n" +
  "";
