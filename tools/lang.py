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
    # SoloGuideRes): a topic per button on the left, its text on the right. The Korean text is the author's own (GLaDOS
    # talking to the two robots); the English follows it.
    "Solo_GuideButton": ("가이드", "Guide"),
    "Solo_GuideTitle": ("가이드", "Guide"),
    "Solo_GuidePing": ("파트너 지시하기", "Directing your partner"),
    "Solo_GuideDescPing": (
        "네 파트너는 고장났어. 스스로 판단하는 회로가 나갔거든. 원래도 쓰인 적 없는 회로긴 했지만. 핑 키를 꾹 누르면 라디얼 메뉴가 열려. "
        "그 고철... 그러니까, 네 파트너가 해줬으면 하는 일을 선택해서 명령해라.",
        "Your partner is broken. Its independent judgment circuit is gone. Not that it was ever used. Hold the ping key and "
        "the radial menu opens. Pick what you want that scrap heap... I mean, your partner, to do, and give the order."),
    "Solo_GuideStop": ("파트너 정지하기", "Stopping your partner"),
    "Solo_GuideDescStop": (
        "가끔은 가만히 있는 게 도움이 될 때도 있지. 네 파트너가 이상한 짓을 시작하면 B를 눌러서 멈출 수 있다. 아니면, 행동 쌓기 상태에서 "
        "마지막으로 쌓은 지시 한 개를 취소하거나, 꾹 눌러서 한 번에 모두 버릴 수도 있지. 키는 키 설정에서 변경할 수 있다. "
        "행동 쌓기에 대해서는 다음 가이드에서 자세히 알려주지.",
        "Sometimes standing still is the most helpful thing. When your partner starts doing something strange, press B to "
        "stop it. Or, while stacking, cancel the last order you stacked, or hold it to throw them all away at once. The key "
        "can be changed in the key settings. I will explain stacking in detail in the next guide."),
    "Solo_GuideStack": ("행동 쌓기", "Stacking actions"),
    "Solo_GuideDescStack": (
        "하나하나 지시하는 게 힘들면, 지시를 쌓아 놓고 한 번에 실행시킬 수도 있어. N을 누르면 행동 쌓기가 시작되고, 그 때부터는 지시가 "
        "행동 쌓기 창에 들어간다. 지시를 충분히 쌓았다면 N을 눌러서 실행해. 마찬가지로 키는 키 설정에서 변경할 수 있다. 앞으로 자주 쓰게 될 거니 잘 익혀두도록.",
        "If giving orders one at a time is too hard for you, you can stack them up and run them all at once. Press N to "
        "start stacking; from then on your orders go into the stack box. When you have stacked enough, press N to run them. "
        "This key can be changed in the key settings too. You will be using it a lot, so learn it well."),
    "Solo_GuideSwap": ("스왑", "Swapping"),
    "Solo_GuideDescSwap": (
        "지시해야할 곳이 보이지 않거나, 봇이 지시를 잘 따르지 못하면 H를 눌러서 네 정신을 파트너의 육체와 맞바꿀 수 있다. 하지만... "
        "혼자 다 하는 건 팀워크라고 할 수 없지. 보정 코스와 허브를 제외한 모든 맵에서 스왑을 한 번이라도 사용하면, 맵에 들어갔을 때 왼쪽 위에 보이는 "
        "배지가 소멸될거야. 배지에 관해서는 다음 가이드에서 자세히 설명해주지.",
        "If you cannot see where to point, or the bot fails to follow orders, press H to swap your mind into your partner's "
        "body. But... doing everything yourself is not teamwork. Swap even once on any map except the Calibration Course and the hub, "
        "and the badge you see in the upper left when the map starts will fizzle. I will explain badges in the next guide."),
    "Solo_GuideBadge": ("노스왑 배지", "No-swap badge"),
    "Solo_GuideDescBadge": (
        "한 번도 스왑하지 않고 맵을 끝까지 완료하면, 팀워크의 증표인 노스왑 배지를 지급해준다. 노스왑 배지는 허브의 레벨 선택 패널에서 확인할 수 있고, "
        "보유하지 않았다면 윤곽선으로 표시 될거야. 얻는 게 그렇게 어렵진 않으니, 다 모으는 걸 목표로 하는 걸 추천하지.",
        "Finish a map without swapping once and you are issued a no-swap badge, a token of teamwork. You can check them on the level select "
        "panels in the hub; the ones you do not have show as outlines. They are not that hard to get, so I recommend you aim "
        "to collect them all."),
    "Solo_GuidePeek": ("봇 시점 보기", "Partner's view"),
    "Solo_GuideDescPeek": (
        "네 파트너가 네 지시를 잘 따르고 있는지 확인하고 싶다면, Tab을 누르면 돼. 누르고 있는 동안, 오른쪽 아래에 네 파트너가 보는 장면이 "
        "똑같이 보이지. 이상한 짓을 할 수도 있으니 항상 감시하라고.",
        "If you want to check that your partner is following your orders, press Tab. While you hold it, the lower right "
        "shows exactly what your partner sees. It might do something strange, so always keep an eye on it."),
    "Solo_GuideReport": ("버그 리포트", "Bug reports"),
    "Solo_GuideDescReport": (
        "네 파트너가 이상하면... 음, 그러니까, 평소보다 더 이상하면, F8을 눌러서 버그 리포트를 전송해라. 내가 직접 확인하고, 네 파트너를 "
        "조금 고쳐볼 것을 고려해볼 것을 고민해보지.\\n\\nMade by 0xKodan",
        "If your partner acts strange... well, I mean, stranger than usual, press F8 to send a bug report. I will look at it "
        "myself, and think about considering fixing your partner a little.\\n\\nMade by 0xKodan"),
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
