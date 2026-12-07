#!/usr/bin/env python3
"""The mod's engine-localized strings: writes mod/resource/solo/solo_<language>.txt (UCS-2 LE with a BOM, like the
game's own resource/*_<language>.txt).

The plugin loads resource/solo/solo_%language%.txt through localize.dll at startup (plugin/solo_radial.cpp
LoadLocalization): English is the base, the game language's file goes over it, so any language without a file of its
own shows English. Text that the engine draws from a #token lives here: the main menu button (coopmode.res), the
action stack box (hud_challenge_stats_panel.res, tools/stackhud.py), the countdown lesson (mod_lessons.txt) and the
swap counter's label. Solo_Lang tells the plugin which language won; the scripts pick their own text (bot chat,
instructor hints) by it (::SoloLang, solo/chat.nut SoloL).

Run: python -I tools/lang.py
"""
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT = os.path.join(ROOT, "mod", "resource", "solo")

# token: (Korean, English)
TOKENS = {
    "Solo_Lang": ("ko", "en"),
    "Solo_PlaySolo": ("혼자 플레이", "Play Solo"),
    "Solo_StackTitle": ("행동 쌓기", "Stacking"),
    "Solo_StackTitleRun": ("행동 실행", "Running"),
    "Solo_StackWheel": ("휠을 사용해 대기 시간 조절", "Scroll to adjust wait time"),
    "Solo_StackEmpty": ("핑으로 행동을 추가", "Ping to add actions"),
    "Solo_StackRun": ("실행", "Run"),
    "Solo_StackCancel": ("취소", "Cancel"),
    "Solo_StackStop": ("정지", "Stop"),
    "Solo_Swaps": ("스왑:", "Swaps:"),
    "Solo_LessonCountdown": ("카운트다운으로 동시 작동·포털 발사 지시",
                             "Hold and select Countdown to time presses and portal shots together"),
}

# file language -> column (Steam calls Korean "koreana"; the game ships both names)
FILES = {"english": 1, "korean": 0, "koreana": 0}


def main():
    os.makedirs(OUT, exist_ok=True)
    for lang, col in FILES.items():
        lines = ['"lang"', "{", '"Language" "%s"' % lang, '"Tokens"', "{"]
        for tok, texts in TOKENS.items():
            text = texts[col].replace('"', '\\"')
            lines.append('"%s" "%s"' % (tok, text))
        lines += ["}", "}", ""]
        path = os.path.join(OUT, "solo_%s.txt" % lang)
        with open(path, "w", encoding="utf-16", newline="\r\n") as f:   # utf-16 = LE with a BOM on Windows
            f.write("\n".join(lines))
        print("wrote", path)


if __name__ == "__main__":
    main()
