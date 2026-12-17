# FLIPSIDE

لعبة ورق بوجهين (مضيء ومظلم) لأندرويد، مبنية على Godot 4.5، مع لعب أونلاين حقيقي عبر سيرفر مستقل.

| | |
|---|---|
| المعمارية وخطة المراحل | `docs/ARCHITECTURE.md` |
| تشغيل السيرفر والتكاليف | `server/DEPLOY.md` |
| سيرفر مجاني على GitHub Codespaces | `server/codespace/README.md` |
| محرك القواعد | `scripts/game_rules/` |
| السيرفر | `server/` |
| عميل الشبكة | `scripts/multiplayer/net_session.gd` (Autoload باسم `Net`) |
| الشاشات | `scenes/multiplayer/` و`scenes/game/` |
| المؤثرات الصوتية | `assets/sounds/` (تُولَّد بالأمر `python3 tools/make_sfx.py`) |

## الاختبارات

```bash
godot --headless --path . -s res://tests/run_tests.gd   # قواعد اللعبة (41 اختباراً)
tests/net/run_net_tests.sh godot                         # الأونلاين: سيرفر حقيقي + عملاء WebSocket
tests/ui/run_ui_smoke.sh godot                           # الشاشات مقابل سيرفر حقيقي
```
تعمل الاختبارات تلقائياً على GitHub Actions مع كل push.

## الحالة

- ✅ المرحلتان 1 و2: هيكل المشروع ومحرك القواعد
- ✅ لعب أونلاين مجاني بدون سيرفر: جوال منشئ الغرفة يدير المباراة، والباقون يتصلون عبر وسيط MQTT عام ومجاني برسائل مشفّرة
- ✅ المرحلة 6: الأونلاين (غرف عامة وخاصة، رمز دعوة، Quick Match، إعادة اتصال، دردشة جاهزة، كتم، منع الغش)
- ✅ المؤثرات الصوتية والاهتزاز
- ⏳ يبقى قبل اعتبار الأونلاين مكتملاً: تشغيل السيرفر على VPS، واختبار أجهزة حقيقية على شبكات مختلفة
- ⏳ المراحل 3 و4 و5 و7 و8 و9: اللعب المحلي ضد الـ AI، والأنيميشن والشيدرات، والحسابات والإحصائيات، والتصدير

الخطوط: Cairo وNoto Emoji، وكلاهما مرخّص بـ SIL Open Font License (`assets/fonts/*-OFL.txt`).
