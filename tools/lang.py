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
    "Solo_PlaySolo": ("홀로 플레이", "Play Solo"),
    "Solo_StackTitle": ("행동 쌓기", "Stacking"),
    "Solo_StackTitleRun": ("행동 실행", "Running"),
    "Solo_StackWheel": ("휠을 사용해 대기 시간 조절", "Scroll to adjust wait time"),
    "Solo_StackEmpty": ("핑으로 행동을 추가", "Ping to add actions"),
    "Solo_StackRun": ("실행", "Run"),
    "Solo_StackCancel": ("실행 취소", "Undo"),
    "Solo_StackStop": ("정지", "Stop"),
    "Solo_Swaps": ("스왑:", "Swaps:"),
    "Solo_LessonCountdown": ("카운트다운으로 동시 작동·포털 발사 지시",
                             "Hold and select Countdown to time presses and portal shots together"),
    # options: the Options dialog's button (options.res) and the settings page (the plugin writes
    # resource/solo/solo_options.res: SoloOptionsRes)
    "Solo_OptionsButton": ("홀로 플레이", "Play Solo"),
    "Solo_OptionsTitle": ("홀로 플레이", "Play Solo"),
    "Solo_OptStackEnd": ("행동 쌓기 실행 후", "After running the stack"),
    "Solo_OptStackKeep": ("행동 남기기", "Keep actions"),
    "Solo_OptStackClear": ("행동 지우기", "Clear actions"),
    "Solo_OptAchievements": ("도전과제 해금", "Achievement unlocks"),
    "Solo_OptOn": ("사용", "On"),
    "Solo_OptOff": ("미사용", "Off"),
    # the page's description on the right of the selected control ("\\n": a line break in the game's text)
    "Solo_DescKeys": ("봇 정지, 행동 쌓기, 스왑, 봇 시점 보기 등 키를 바꿉니다. 목록의 '홀로 플레이' 항목에 모여 있습니다.",
                      "Change the keys, including Bot: stop, Stack actions, Swap and Bot's view, under 'Play Solo' in the list."),
    "Solo_DescStackEnd": ("쌓은 행동을 끝까지 실행한 뒤 어떻게 할지 정합니다.",
                          "What happens to the stacked actions once a run finishes."),
    "Solo_DescAchievements": ("홀로 플레이 중에도 도전과제를 얻을 수 있게 합니다.\\n\\n바꾼 설정은 다음 맵부터 적용됩니다.",
                              "Lets achievements unlock while playing solo.\\n\\nA change takes effect from the next map."),
    # Options > Keyboard/Mouse > Edit keys: the mod's category (scripts/kb_act.lst in pak02_dir.vpk)
    "Solo_KeysTitle": ("홀로 플레이", "Play Solo"),
    "Solo_KeyStop": ("봇 정지", "Bot: stop"),
    "Solo_KeyStack": ("행동 쌓기 / 실행", "Stack actions / run"),
    "Solo_KeyNow": ("쌓지 않고 실행", "Run without stacking"),
    "Solo_KeySwap": ("스왑", "Swap"),
    "Solo_KeyPeek": ("봇 시점 보기", "Bot's view"),
    "Solo_KeyReport": ("버그 리포트 저장", "Save bug report"),
    # the pause menu's Guide button (ingamemainmenu_solo.res) and its page (the plugin writes resource/solo/solo_guide.res:
    # SoloGuideRes): a topic per button on the left, its text on the right. The keys named are the defaults.
    "Solo_GuideButton": ("가이드", "Guide"),
    "Solo_GuideTitle": ("가이드", "Guide"),
    "Solo_GuidePing": ("봇에게 지시하기", "Directing the bot"),
    "Solo_GuideDescPing": ("핑 키를 누르고 있으면 라디얼 메뉴가 열립니다. 가리킨 곳에 맞는 행동을 골라 봇에게 지시합니다. 이동, 버튼 누르기, 큐브 집기, 포털 쏘기, 포털 들어가기 같은 것들입니다.\\n\\n"
                           "핑 키를 짧게 누르면 봇이 그곳을 바라봅니다. 반사 큐브를 들고 있으면 레이저를 그쪽으로 꺾습니다.",
                           "Hold the ping key to open the radial menu and pick what the bot does at the spot you point at, such as move, press a button, pick up a cube, shoot a portal or go through one.\\n\\n"
                           "Tap the ping key and the bot looks there. Holding a reflection cube, it turns the laser that way."),
    "Solo_GuideStop": ("봇 정지", "Stopping the bot"),
    "Solo_GuideDescStop": ("B를 누르면 봇이 하던 일을 멈춥니다.\\n\\n"
                           "행동을 쌓는 중에는 짧게 누르면 마지막 행동을 빼고, 길게 누르면 쌓은 행동을 모두 지웁니다. 쌓은 행동을 실행하는 중에는 실행만 멈추고 행동은 남습니다.",
                           "Press B and the bot stops what it is doing.\\n\\n"
                           "While stacking, a tap takes the last action off and holding it clears the stack. While a stack runs, it stops the run and keeps the actions."),
    "Solo_GuideStack": ("행동 쌓기", "Stacking actions"),
    "Solo_GuideDescStack": ("N을 누르면 행동 쌓기가 시작되어, 그 뒤로 핑으로 지시한 행동이 바로 실행되지 않고 차례로 쌓입니다. 다시 N을 누르면 봇이 쌓은 순서대로 하나씩 실행합니다.\\n\\n"
                            "Alt를 누른 채 핑하면 쌓지 않고 바로 실행합니다.\\n\\n"
                            "실행이 끝난 뒤 행동을 남길지는 설정에서 고릅니다. Alt+N으로 실행하면 그 설정을 반대로 적용합니다.",
                            "Press N to start stacking: actions you ping from then on wait in a list instead of running at once. Press N again and the bot does them one by one, in order.\\n\\n"
                            "Hold Alt while pinging to have it done at once.\\n\\n"
                            "Whether the actions stay after a run is set in the options. Alt+N runs the stack the other way."),
    "Solo_GuideCountdown": ("카운트다운", "Countdown"),
    "Solo_GuideDescCountdown": ("행동을 쌓는 중에 라디얼 메뉴에서 카운트다운을 고르면 대기가 쌓입니다. 카운트다운을 가리킨 채 휠을 굴리면 1~9초로 바꿀 수 있습니다.\\n\\n"
                                "대기 뒤에 버튼, 레버, 포털을 쌓으면 봇이 0이 되는 순간에 실행해서, 직접 같이 누르거나 쏠 수 있습니다.\\n\\n"
                                "카운트다운은 행동 쌓기에서만 동작합니다.",
                                "While stacking, pick Countdown in the radial menu to stack a wait. Scroll the wheel while pointing at it to set 1 to 9 seconds.\\n\\n"
                                "Stack a button, lever or portal after it and the bot acts on zero, so you can press or shoot at the same moment.\\n\\n"
                                "Countdown works only while stacking."),
    "Solo_GuideSwap": ("스왑", "Swapping"),
    "Solo_GuideDescSwap": ("H를 누르면 두 캐릭터의 위치, 시점, 포털을 맞바꿉니다. 조작하는 사람은 그대로이고, 봇이 서 있던 자리에서 이어서 플레이합니다.\\n\\n"
                           "봇에게 맡기기 어려운 일이 있을 때 쓰세요.",
                           "Press H to trade places with the bot: position, view and portals swap. You keep playing from where the bot stood.\\n\\n"
                           "Use it when something is hard to leave to the bot."),
    "Solo_GuideBadge": ("노스왑 배지", "No-swap badge"),
    "Solo_GuideDescBadge": ("한 번도 스왑하지 않고 맵을 끝내면 노스왑 배지를 받습니다. 처음 스왑하는 순간 화면의 배지가 사라집니다.\\n\\n"
                            "가장 이상적인 플레이는 스왑 없이 봇에게 지시만으로 푸는 것입니다.",
                            "Finish a map without swapping once to earn the no-swap badge. The badge on screen fizzles at the first swap.\\n\\n"
                            "The ideal run solves the map by directing the bot alone."),
    "Solo_GuidePeek": ("봇 시점 보기", "Bot's view"),
    "Solo_GuideDescPeek": ("Tab을 누르고 있는 동안 봇이 보는 화면을 함께 봅니다.",
                           "Hold Tab to see what the bot sees."),
    "Solo_GuideReport": ("버그 리포트", "Bug reports"),
    "Solo_GuideDescReport": ("봇이 이상하게 움직이면 그 자리에서 F8을 누르세요. 상황이 게임 폴더 안 portal2 폴더의 solo_report.txt에 저장됩니다.\\n\\n"
                             "키는 설정 > 키보드/마우스의 '홀로 플레이' 항목에서 바꿀 수 있습니다.",
                             "If the bot acts strangely, press F8 right there. The situation is saved to solo_report.txt in the game's portal2 folder.\\n\\n"
                             "The keys can be changed under 'Play Solo' in Options > Keyboard/Mouse."),
    # the game's own token (pause menu > Go to Calibration Course, its confirmation): entering calibration resets the
    # whole Play Solo run (solo/progress.nut SoloProgressNewRun). AddFile puts a token already loaded over the game's.
    "Portal2UI_GoToCalibrationConfMsg": (
        "파트너와 본인을 보정 코스로 이동하시겠습니까?\\n진입하는 순간 홀로 플레이의 진행 상황이 모두 초기화됩니다.",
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
