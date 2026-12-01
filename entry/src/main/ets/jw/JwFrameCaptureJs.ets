/**
 * JwFrameCaptureJs - Android ui/screen/imports/JwWebViewLoginScreen.kt CAPTURE_FRAMES_JS_TEMPLATE JS 真源逐字节同源移植。
 * 三重闸: 模板占位断言 + 回读重构断言 + node --check。
 * 不变量: JS 与 Android 仓 main 逐字节相等 (跨语言 invariant)。
 */

/** Android 真源逐字节同源移植 (回读重构断言 + node --check 过闸)。 */
export const CAPTURE_FRAMES_JS: string =
  "\n" +
  "(function(maxDepth){\n" +
  "  function snap(win, name, src, depth, path){\n" +
  "    var html = null, blocked = '';\n" +
  "    try { html = win.document.documentElement.outerHTML; }\n" +
  "    catch(e) {\n" +
  "      try { blocked = win.location.hostname || ''; } catch(_) { blocked = ''; }\n" +
  "      if (!blocked) { blocked = String(src || 'unknown'); }\n" +
  "    }\n" +
  "    return {name:(name===undefined||name==='')?null:name,\n" +
  "            src:(src===undefined||src==='')?null:src,\n" +
  "            depth:depth, path:path.slice(), html:html, blocked:blocked};\n" +
  "  }\n" +
  "  function walk(win, depth, path, out){\n" +
  "    if (depth > maxDepth) return;\n" +
  "    var d; try { d = win.document; } catch(e) { return; }\n" +
  "    if (depth === 0) { out.push(snap(win, '(top)', win.location.href, 0, [])); }\n" +
  "    var tags = ['frame','iframe'];\n" +
  "    for (var t = 0; t < tags.length; t++) {\n" +
  "      var els; try { els = d.getElementsByTagName(tags[t]); } catch(e) { els = []; }\n" +
  "      for (var i = 0; i < els.length; i++) {\n" +
  "        var el = els[i];\n" +
  "        var nm = el.name || el.id || (tags[t] + '_' + i);\n" +
  "        var p = path.concat([nm]);\n" +
  "        var cw = null;\n" +
  "        try { cw = el.contentWindow; } catch(e) { cw = null; }\n" +
  "        if (!cw) {\n" +
  "          out.push({name:nm, src:el.src||null, depth:depth+1, path:p, html:null,\n" +
  "                    blocked: el.src ? String(el.src) : 'no-contentWindow'});\n" +
  "          continue;\n" +
  "        }\n" +
  "        out.push(snap(cw, nm, el.src, depth+1, p));\n" +
  "        walk(cw, depth+1, p, out);\n" +
  "      }\n" +
  "    }\n" +
  "  }\n" +
  "  var out = [];\n" +
  "  walk(window, 0, [], out);\n" +
  "  return JSON.stringify({ok:true, url:location.href, depth:maxDepth, frames:out});\n" +
  "})\n" +
  "";
