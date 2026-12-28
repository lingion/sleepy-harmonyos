// 缩短后的 13 条说明文案与安卓逐字一致 (lingion/sleepy#574)。
import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

const EXPECTED = {
  "base": {
    "about_feedback_detail": "通过 GitHub Issue 或邮件反馈",
    "about_update_check_detail": "启动时检查，有新版本在本页提示",
    "export_ics_subtitle": "可导入系统、Google、Apple 日历",
    "export_json_subtitle": "完整课表，可导入 WakeUp 等同类 App",
    "export_web_link_subtitle": "加密链接，打开即可在网页预览课表",
    "holiday_makeup_subtitle": "每张课表单独设置。未设置的放假日按当天星期取课，不会猜测。",
    "holiday_mapping_explanation": "未配置的法定节假日仍按放假处理。映射只对当前课表生效，会影响课程和各类提醒。一般无需设置，学校有特殊安排时除外。",
    "import_ai_subtitle": "复制提示词，让 AI 把课表转成 sleepy-v1 文本",
    "reminder_date_rules_subtitle": "开启后可按日期类型分别设置，对所有提醒和上课自动勿扰生效",
    "settings_nearest_busy_day_sub": "今天没有剩余课程时，显示下一个有课日",
    "settings_vert_punct_sub": "课名竖排时，（）《》等符号改用竖排字形",
    "settings_widget_shared_display_sub": "显示哪些星期、没课时显示哪天，App 与小组件共用",
    "theme_editor_manual_desc": "指定主色、强调色与表面中性色"
  },
  "en_US": {
    "about_feedback_detail": "Report on GitHub or by email",
    "about_update_check_detail": "Checks on start and shows new versions here",
    "export_ics_subtitle": "For system, Google or Apple Calendar",
    "export_json_subtitle": "Full schedule, importable by WakeUp and similar",
    "export_web_link_subtitle": "Encrypted link to preview on the web",
    "holiday_makeup_subtitle": "Set per timetable. Unmapped make-up days keep their own schedule — nothing is guessed.",
    "holiday_mapping_explanation": "Public holidays without a mapping stay days off. A mapping applies only to the current timetable and affects its classes and reminders. You only need one if your school has a special arrangement.",
    "import_ai_subtitle": "Copy a prompt so AI can turn your timetable into sleepy-v1 text",
    "reminder_date_rules_subtitle": "Set each date type separately. Applies to all reminders and class DND",
    "settings_nearest_busy_day_sub": "Jump to the next class day when none remain today",
    "settings_vert_punct_sub": "Use vertical forms of ( ) 《 》 in vertical course names",
    "settings_widget_shared_display_sub": "Days shown and what appears on free days, for the app and widgets",
    "theme_editor_manual_desc": "Set primary, accent and surface colors"
  },
  "es_ES": {
    "about_feedback_detail": "Informa en GitHub o por correo",
    "about_update_check_detail": "Comprueba al iniciar y avisa en esta página",
    "export_ics_subtitle": "Para calendarios del sistema, Google o Apple",
    "export_json_subtitle": "Horario completo, compatible con WakeUp",
    "export_web_link_subtitle": "Enlace cifrado para verlo en la web",
    "holiday_makeup_subtitle": "Se configura por horario. Los días de recuperación sin asignar conservan su propio horario; no se hacen suposiciones.",
    "holiday_mapping_explanation": "Los festivos sin asignación siguen siendo días libres. Una asignación solo afecta a las clases y los recordatorios del horario actual. Solo la necesitas si tu centro tiene una disposición especial.",
    "import_ai_subtitle": "Copia el prompt para que la IA convierta tu horario en texto sleepy-v1",
    "reminder_date_rules_subtitle": "Configura cada tipo de fecha. Se aplica a todos los recordatorios y a No molestar en clase",
    "settings_nearest_busy_day_sub": "Salta al próximo día con clases si hoy no quedan",
    "settings_vert_punct_sub": "Usa formas verticales de ( ) 《 》 en los nombres verticales",
    "settings_widget_shared_display_sub": "Días visibles y qué mostrar sin clases, en la app y los widgets",
    "theme_editor_manual_desc": "Define los colores principal, de acento y de superficie"
  },
  "ja_JP": {
    "about_feedback_detail": "GitHub Issue またはメールで報告",
    "about_update_check_detail": "起動時に確認し、新版があればこのページに表示します",
    "export_ics_subtitle": "各種カレンダーに取り込めます",
    "export_json_subtitle": "完全な時間割。WakeUp などに取り込み可能",
    "export_web_link_subtitle": "暗号化リンクで時間割をウェブ表示",
    "holiday_makeup_subtitle": "時間割ごとに設定します。未設定の振替出勤日はその曜日自体の時間割を表示し、自動で推測しません。",
    "holiday_mapping_explanation": "未設定の法定祝日は休日として扱います。振替設定は現在の時間割だけに適用され、授業と各種通知に反映されます。学校独自の予定がなければ設定は不要です。",
    "import_ai_subtitle": "プロンプトをコピーし、AI で sleepy-v1 テキストに変換します",
    "reminder_date_rules_subtitle": "オンにすると日付の種類ごとに設定できます。すべての通知と授業中のおやすみモードに適用されます",
    "settings_nearest_busy_day_sub": "残りの授業がないとき次の授業日を表示",
    "settings_vert_punct_sub": "縦書きの授業名で（）《》などを縦書き字形にします",
    "settings_widget_shared_display_sub": "表示する曜日と授業がない日の表示。アプリとウィジェット共通",
    "theme_editor_manual_desc": "メイン、アクセント、サーフェスの色を指定"
  },
  "zh_CN": {
    "about_feedback_detail": "通过 GitHub Issue 或邮件反馈",
    "about_update_check_detail": "启动时检查，有新版本在本页提示",
    "export_ics_subtitle": "可导入系统、Google、Apple 日历",
    "export_json_subtitle": "完整课表，可导入 WakeUp 等同类 App",
    "export_web_link_subtitle": "加密链接，打开即可在网页预览课表",
    "holiday_makeup_subtitle": "每张课表单独设置。未设置的放假日按当天星期取课，不会猜测。",
    "holiday_mapping_explanation": "未配置的法定节假日仍按放假处理。映射只对当前课表生效，会影响课程和各类提醒。一般无需设置，学校有特殊安排时除外。",
    "import_ai_subtitle": "复制提示词，让 AI 把课表转成 sleepy-v1 文本",
    "reminder_date_rules_subtitle": "开启后可按日期类型分别设置，对所有提醒和上课自动勿扰生效",
    "settings_nearest_busy_day_sub": "今天没有剩余课程时，显示下一个有课日",
    "settings_vert_punct_sub": "课名竖排时，（）《》等符号改用竖排字形",
    "settings_widget_shared_display_sub": "显示哪些星期、没课时显示哪天，App 与小组件共用",
    "theme_editor_manual_desc": "指定主色、强调色与表面中性色"
  },
  "zh_TW": {
    "about_feedback_detail": "透過 GitHub Issue 或電子郵件回報",
    "about_update_check_detail": "啟動時檢查，有新版本在本頁提示",
    "export_ics_subtitle": "可匯入系統、Google、Apple 日曆",
    "export_json_subtitle": "完整課表，可匯入 WakeUp 等同類 App",
    "export_web_link_subtitle": "加密連結，開啟即可在網頁預覽課表",
    "holiday_makeup_subtitle": "每張課表個別設定。未設定的補班日照常顯示當天課表，不會替你猜測。",
    "holiday_mapping_explanation": "未設定的法定假日仍按放假處理。對應只套用於目前課表，會影響課程和各類提醒。一般不需要設定，學校有特殊安排時除外。",
    "import_ai_subtitle": "複製提示詞，讓 AI 把課表轉成 sleepy-v1 文字",
    "reminder_date_rules_subtitle": "開啟後可按日期類型分別設定，對所有提醒和上課自動勿擾生效",
    "settings_nearest_busy_day_sub": "今天沒有剩餘課程時，顯示下一個有課日",
    "settings_vert_punct_sub": "課名直排時，（）《》等符號改用直排字形",
    "settings_widget_shared_display_sub": "顯示哪些星期、沒課時顯示哪天，App 與小工具共用",
    "theme_editor_manual_desc": "指定主色、強調色與表面中性色"
  }
};

for (const [locale, strings] of Object.entries(EXPECTED)) {
  test(`${locale} 缩短文案与安卓一致`, () => {
    const file = new URL(`../../entry/src/main/resources/${locale}/element/string.json`, import.meta.url);
    const actual = new Map(JSON.parse(fs.readFileSync(file, 'utf8')).string.map((s) => [s.name, s.value]));
    for (const [name, value] of Object.entries(strings)) {
      assert.equal(actual.get(name), value, name);
    }
  });
}
