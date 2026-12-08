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
    # options: the Options dialog's button (options.res) and the settings page (the plugin writes
    # resource/solo/solo_options.res: SoloOptionsRes)
    "Solo_OptionsButton": ("혼자 플레이", "Play Solo"),
    "Solo_OptionsTitle": ("혼자 플레이", "Play Solo"),
    "Solo_OptStackEnd": ("행동 쌓기 실행 후", "After running the stack"),
    "Solo_OptStackKeep": ("행동 남기기", "Keep actions"),
    "Solo_OptStackClear": ("행동 지우기", "Clear actions"),
    "Solo_OptAchievements": ("도전과제 해금", "Achievement unlocks"),
    "Solo_OptOn": ("사용", "On"),
    "Solo_OptOff": ("미사용", "Off"),
    # the page's description on the right of the selected control ("\\n": a line break in the game's text)
    "Solo_DescKeys": ("봇 정지, 행동 쌓기, 스왑, 봇 시점 보기 등 키를 바꿉니다. 목록의 '혼자 플레이' 항목에 모여 있습니다.",
                      "Change the keys, including Bot: stop, Stack actions, Swap and Bot's view, under 'Play Solo' in the list."),
    "Solo_DescStackEnd": ("쌓은 행동을 끝까지 실행한 뒤 어떻게 할지 정합니다.",
                          "What happens to the stacked actions once a run finishes."),
    "Solo_DescAchievements": ("혼자 플레이 중에도 도전과제를 얻을 수 있게 합니다.\\n\\n바꾼 설정은 다음 맵부터 적용됩니다.",
                              "Lets achievements unlock while playing solo.\\n\\nA change takes effect from the next map."),
    # Options > Keyboard/Mouse > Edit keys: the mod's category (scripts/kb_act.lst in pak02_dir.vpk)
    "Solo_KeysTitle": ("혼자 플레이", "Play Solo"),
    "Solo_KeyStop": ("봇 정지", "Bot: stop"),
    "Solo_KeyStack": ("행동 쌓기 / 실행", "Stack actions / run"),
    "Solo_KeyNow": ("누른 채 핑: 바로 실행 (쌓기 중)", "Hold + ping: do now (while stacking)"),
    "Solo_KeySwap": ("스왑", "Swap"),
    "Solo_KeyPeek": ("봇 시점 보기", "Bot's view"),
    "Solo_KeyReport": ("버그 리포트 저장", "Save bug report"),
    # the game's own token (pause menu > Go to Calibration Course, its confirmation): entering calibration resets the
    # whole Play Solo run (solo/progress.nut SoloProgressNewRun). AddFile puts a token already loaded over the game's.
    "Portal2UI_GoToCalibrationConfMsg": (
        "파트너와 본인을 보정 코스로 이동하시겠습니까?\\n진입하는 순간 혼자 플레이의 진행 상황이 모두 초기화됩니다.",
        "Are you sure you want to take you and your partner to the Calibration Course?\\nAll Play Solo progress will be reset the moment you enter it."),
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
