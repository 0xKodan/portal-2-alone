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
    "Solo_PlayCoopChambers": ("협동 실험실 홀로 플레이", "Play Co-op Chambers Solo"),   # the community menu (puzzlemakermenu.res)
    "Solo_StackTitle": ("행동 쌓기", "Stacking"),
    "Solo_StackTitleRun": ("행동 실행", "Running"),
    "Solo_StackWheel": ("휠을 사용해 대기 시간 조절", "Scroll to adjust wait time"),
    "Solo_StackEmpty": ("핑으로 행동을 추가", "Ping to add actions"),
    "Solo_StackRun": ("실행", "Run"),
    "Solo_StackCancel": ("실행 취소", "Undo"),
    "Solo_StackStop": ("정지", "Stop"),
    "Solo_Swaps": ("스왑:", "Swaps:"),
    # (the wheel's wait wedge is Countdown only while stacking - Follow otherwise)
    "Solo_LessonCountdown": ("행동 쌓기 중에 카운트다운으로 동시 작동과 포털 발사 지시",
                             "While stacking, hold and select Countdown to time presses and portal shots together"),
    # options: the Options dialog's button (options.res) and the settings page (the plugin writes
    # resource/solo/solo_options.res: SoloOptionsRes)
    "Solo_OptionsButton": ("홀로 플레이", "Play Solo"),
    "Solo_OptionsTitle": ("홀로 플레이", "Play Solo"),
    "Solo_OptQuickPing": ("짧은 핑", "Quick ping"),
    "Solo_OptQuickLook": ("보기", "Look"),
    "Solo_OptQuickAuto": ("자동 행동", "Auto action"),
    "Solo_OptStackEnd": ("행동 쌓기 실행 후", "After running the stack"),
    "Solo_OptStackKeep": ("행동 남기기", "Keep actions"),
    "Solo_OptStackClear": ("행동 지우기", "Clear actions"),
    "Solo_OptAchievements": ("도전과제 해금", "Achievement unlocks"),
    "Solo_OptOn": ("사용", "On"),
    "Solo_OptOff": ("미사용", "Off"),
    # the page's description on the right of the selected control ("\\n": a line break in the game's text)
    "Solo_DescKeys": ("봇 정지, 행동 쌓기, 스왑, 봇 시점 보기 등 키를 바꿉니다. 목록의 '홀로 플레이' 항목에 모여 있습니다.",
                      "Change the keys, including Bot: stop, Stack actions, Swap and Bot's view, under 'Play Solo' in the list."),
    "Solo_DescQuickPing": ("핑 키를 짧게 눌렀을 때(핑 메뉴의 가운데) 봇이 할 일을 정합니다.\\n\\n"
                           "자동 행동: 포탈을 쏠 수 있는 벽과 천장에는 포탈 쏘기, 바닥에는 이동, 버튼은 누르기, "
                           "바닥 버튼은 올라가기(큐브를 들고 있으면 큐브 놓기), 큐브는 집기(들고 있는 큐브면 내려놓기), "
                           "포탈은 들어가기, 신뢰성 도약 발판은 타기를 합니다. "
                           "그 밖의 곳은 보기입니다.\\n\\n보기: 봇이 가리킨 곳을 바라봅니다.",
                           "What the bot does on a tap of the ping key (the ping menu's centre).\\n\\n"
                           "Auto action: shoots a portal on portalable walls and ceilings, moves on floors, presses "
                           "buttons, stands on floor buttons (or puts the cube it holds on them), picks up cubes "
                           "(or puts down the one it holds), walks into portals and rides Aerial Faith Plates. Anything else is a look.\\n\\nLook: the bot looks at "
                           "the spot."),
    "Solo_DescStackEnd": ("쌓은 행동을 끝까지 실행한 뒤 어떻게 할지 정합니다.",
                          "What happens to the stacked actions once a run finishes."),
    "Solo_DescAchievements": ("일부 도전과제는 홀로 플레이에 맞춘 특별한 조건으로 얻습니다.\\n\\n"
                              "바꾼 설정은 다음 맵부터 적용됩니다.",
                              "Some achievements have special conditions for solo play.\\n\\n"
                              "A change takes effect from the next map."),
    # Reset Play Solo: the page's last button and the game's message box asking first (SoloResetAsk)
    "Solo_OptReset": ("홀로 플레이 초기화", "Reset Play Solo"),
    "Solo_DescReset": ("코스 진행도, 노스왑 배지, 도전과제 진행 내역, 허브 점수판 기록을 모두 지우고 캘리브레이션부터 "
                       "다시 시작합니다.\\n\\n설정과 키는 그대로 남고, 이미 해금한 도전과제는 취소되지 않습니다.",
                       "Clears course progress, no-swap badges, achievement progress and the hub scoreboard, and starts "
                       "over from calibration.\\n\\nSettings and keys stay, and achievements already unlocked stay "
                       "unlocked."),
    "Solo_ResetTitle": ("홀로 플레이 초기화", "Reset Play Solo"),
    "Solo_ResetMsg": ("코스 진행도, 노스왑 배지, 도전과제 진행 내역, 허브 점수판 기록을 모두 지웁니다. 다음 홀로 플레이는 "
                      "캘리브레이션부터 시작합니다.\\n\\n되돌릴 수 없습니다. 초기화할까요?",
                      "This clears course progress, no-swap badges, achievement progress and the hub scoreboard. The "
                      "next Play Solo starts from calibration.\\n\\nThis cannot be undone. Reset?"),
    "Solo_ResetMsgGame": ("코스 진행도, 노스왑 배지, 도전과제 진행 내역, 허브 점수판 기록을 모두 지웁니다. 진행 중인 게임은 "
                          "끝나고 메인 메뉴로 돌아가며, 다음 홀로 플레이는 캘리브레이션부터 시작합니다.\\n\\n되돌릴 수 "
                          "없습니다. 초기화할까요?",
                          "This clears course progress, no-swap badges, achievement progress and the hub scoreboard. "
                          "The current game ends and you go back to the main menu. The next Play Solo starts from "
                          "calibration.\\n\\nThis cannot be undone. Reset?"),
    "Solo_ResetOk": ("초기화", "Reset"),
    # the bug report window (F8: the plugin builds (in memory) resource/solo/solo_report.res, SoloReportRes)
    "Solo_ReportTitle": ("버그 리포트", "Bug report"),
    "Solo_ReportPickInfo": ("최근 진행한 8개의 맵 중 문제가 발생했던 맵을 선택해 주세요.",
                            "Pick the map where the problem happened, from the last 8 maps you played."),
    "Solo_ReportInfo": ("무슨 문제가 있었는지 구체적으로 적어 주세요. 적은 내용과 선택한 맵의 로그가 개발자의 서버에 "
                        "전송됩니다. 개인정보는 포함하지 마세요.",
                        "Tell us what went wrong, in as much detail as you can. Your note and the log of the map you "
                        "picked are sent to the developer's server. Leave out any personal information."),
    "Solo_ReportSave": ("보내기", "Send"),
    # the send notice (the game's wait screen and message box: ReportNoticeFrame); %id% is the server's report number
    "Solo_ReportSending": ("리포트 전송 중...", "Sending the report..."),
    "Solo_ReportSentTitle": ("리포트 전송됨", "Report sent"),
    "Solo_ReportSentMsg": ("리포트가 성공적으로 전송되었습니다.", "The report was sent."),
    "Solo_ReportSentNum": ("리포트 번호 %id%", "Report number %id%"),
    "Solo_ReportSendFailTitle": ("리포트 전송 실패", "Report not sent"),
    "Solo_ReportSendFailMsg": ("알 수 없는 오류로 리포트가 전송되지 않았습니다. 대신 바탕 화면에 저장했습니다.",
                               "The report could not be sent because of an unknown error. It was saved on your desktop "
                               "instead."),
    "Solo_ReportSendFailMsgGame": ("알 수 없는 오류로 리포트가 전송되지 않았습니다. 대신 게임 폴더 안의 portal2 폴더에 저장했습니다.",
                                   "The report could not be sent because of an unknown error. It was saved in the "
                                   "portal2 folder inside the game folder instead."),
    "Solo_ReportFailTitle": ("리포트 저장 실패", "Report not saved"),
    "Solo_ReportFailMsg": ("알 수 없는 오류로 리포트가 저장되지 않았습니다.", "The report could not be saved because of an unknown error."),
    # Options > Keyboard/Mouse > Edit keys: the mod's category (scripts/kb_act.lst in pak02_dir.vpk)
    "Solo_KeysTitle": ("홀로 플레이", "Play Solo"),
    "Solo_KeyStop": ("봇 정지", "Bot: stop"),
    "Solo_KeyStack": ("행동 쌓기 / 실행", "Stack actions / run"),
    "Solo_KeyNow": ("쌓지 않고 실행", "Run without stacking"),
    "Solo_KeyNowMenu": ("쌓지 않고 핑하기", "Ping without stacking"),
    "Solo_KeyStackClear": ("쌓은 행동 모두 버리기", "Discard stacked actions"),
    "Solo_KeySwap": ("스왑", "Swap"),
    "Solo_KeyPeek": ("봇 시점 보기", "Bot's view"),
    "Solo_KeyReport": ("버그 리포트", "Bug report"),
    # the pause menu's Guide button (ingamemainmenu_solo.res) and its page (the plugin builds resource/solo/solo_guide.res in memory:
    # SoloGuideRes): a topic per button on the left, its text on the right (written in GLaDOS's voice, talking to the
    # two robots, in Korean and English).
    "Solo_GuideButton": ("가이드", "Guide"),
    "Solo_GuideTitle": ("가이드", "Guide"),
    "Solo_GuidePing": ("파트너 지시하기", "Directing your partner"),
    "Solo_GuideDescPing": (
        "네 파트너는 고장 났어. 스스로 판단하는 회로가 나갔거든. 원래도 쓰인 적 없는 회로긴 했지만. 핑 키를 꾹 누르면 라디얼 메뉴가 열려. "
        "그 고철... 그러니까, 네 파트너가 해줬으면 하는 일을 선택해서 명령해라.",
        "Your partner is broken. Its independent judgment circuit is fried. Not that it was getting much use anyway. Hold "
        "the ping key to open the radial menu, then pick what you want that scrap heap... excuse me, your partner, to do "
        "and give the order."),
    "Solo_GuideStop": ("파트너 정지하기", "Stopping your partner"),
    "Solo_GuideDescStop": (
        "가끔은 가만히 있는 게 제일 도움이 될 때도 있지. 네 파트너가 엉뚱한 짓을 시작하면 B를 눌러서 멈출 수 있다. 행동 쌓기 중이라면 "
        "마지막으로 쌓은 지시 한 개를 취소하거나, 꾹 눌러서 한 번에 전부 버릴 수도 있지. 그것조차 귀찮다면 V를 한 번만 눌러도 전부 버려진다. 키는 키 설정에서 변경할 수 있다. "
        "행동 쌓기에 대해서는 다음 가이드에서 자세히 알려주지.",
        "Sometimes standing still is the most helpful thing it can do. If your partner starts acting erratically, press B "
        "to make it stop. While stacking, press it to undo the last order, or hold it to scrap the entire list. If even "
        "that is too much effort, a single press of V scraps it all. You can "
        "rebind these keys in the settings. I'll explain stacking in detail in the next guide."),
    "Solo_GuideStack": ("행동 쌓기", "Stacking actions"),
    "Solo_GuideDescStack": (
        "하나하나 지시하는 것도 벅차다면, 지시를 쌓아 놓고 한 번에 실행시킬 수도 있어. N을 누르면 행동 쌓기가 시작되고, 그때부터는 지시가 "
        "행동 쌓기 창에 들어간다. 지시를 충분히 쌓았다면 N을 다시 눌러서 실행해. 쌓는 도중에 당장 시킬 일이 생기면 핑 키 대신 G를 꾹 "
        "눌러서 지시해라. 그 지시는 쌓이지 않고 바로 실행된다. 마찬가지로 키는 키 설정에서 변경할 수 있다. "
        "앞으로 꽤 자주 쓰게 될 테니, 제발 까먹지 말고 잘 익혀두도록.",
        "If giving orders one at a time is already too much for you, you can stack them up and execute them all at once. "
        "Press N to start stacking; every order after that goes into the stack box. Once you've stacked enough, press N "
        "again to run them. If something needs doing right now while you're stacking, hold G instead of the ping key to "
        "give that order; it skips the stack and is carried out at once. These keys can be rebound in the settings too. You'll be relying on it a lot, so do try to "
        "remember it."),
    "Solo_GuideSwap": ("스왑", "Swapping"),
    "Solo_GuideDescSwap": (
        "지시해야 할 곳이 보이지 않거나, 파트너가 지시를 영 따르지 못하면 H를 눌러서 네 정신을 파트너의 육체와 맞바꿀 수 있다. 하지만... "
        "혼자 다 하는 건 팀워크라고 할 수 없지. 보정 코스와 허브를 제외한 모든 맵에서 스왑을 한 번이라도 사용하면, 맵에 들어갔을 때 "
        "왼쪽 위에 보이는 배지가 소멸될 거야. 배지에 관해서는 다음 가이드에서 자세히 설명해주지.",
        "If you can't see where to point, or your partner simply refuses to cooperate, press H to swap your mind into its "
        "chassis. But... doing everything yourself is hardly teamwork. Swap even once on any map outside the Calibration "
        "Course and the hub, and the badge in the upper left will fizzle away. I'll explain badges in the next guide."),
    "Solo_GuideBadge": ("노스왑 배지", "No-swap badge"),
    "Solo_GuideDescBadge": (
        "한 번도 스왑하지 않고 맵을 끝까지 완료하면, 팀워크의 증표인 노스왑 배지를 지급해준다. 노스왑 배지는 허브의 레벨 선택 패널에서 "
        "확인할 수 있고, 보유하지 않았다면 빈 윤곽선으로 표시될 거야. 얻는 게 그렇게 어렵지도 않으니까, 다 모으는 걸 목표로 해보도록 해.",
        "Finish a map without swapping once and you're issued a no-swap badge, an official token of teamwork. You can "
        "check them on the level select panels in the hub; the ones you're missing appear as empty outlines. They aren't "
        "particularly hard to earn, so do try not to embarrass yourself by leaving any blank."),
    "Solo_GuideWorkshop": ("커뮤니티 실험실", "Community test chambers"),
    "Solo_GuideDescWorkshop": (
        "커뮤니티 실험실에도 네 파트너를 데려갈 수 있다. 커뮤니티 실험실 메뉴의 '협동 실험실 홀로 플레이'로 들어가면 돼. 다만 거기서는 "
        "노스왑 배지를 지급하지 않아. 스왑이 없어도 진행되도록 나만큼 치밀하게 실험을 설계하는 사람은 드물지. 그러니 거기서는 눈치 보지 "
        "말고 마음껏 스왑하면서 플레이하도록 해라.",
        "You can bring your partner into community test chambers too. Just choose Play Co-op Chambers Solo in the "
        "Community Test Chambers menu. No-swap badges aren't issued there, though. Few people design tests as "
        "meticulously as I do, so that they can be solved without swapping. So don't hold back, and swap as much as you "
        "like."),
    "Solo_GuideSettings": ("설정", "Settings"),
    "Solo_GuideDescSettings": (
        "옵션의 '홀로 플레이' 메뉴도 한 번 들여다보는 게 좋을 거야. 조작 키부터 도전과제 해금 여부, 몇 가지 자잘한 동작 방식까지 거기서 "
        "바꿀 수 있다. 내가 굳이 알려주지 않은 쓸만한 단축키도 몇 개 숨어 있으니, 찾아내는 건 네 몫이다. 나중에 손에 안 맞는다고 "
        "불평하지 말고, 지금 맞춰 두도록.",
        "You should take a look at the Play Solo menu in Options too. You can change your key bindings, achievement "
        "unlocks, and a few other behaviors there. There are also a few handy shortcuts I didn't bother to mention. "
        "Finding them is your job. Set them up now, so I don't have to hear you complain about the controls later."),
    "Solo_GuideReport": ("버그 리포트", "Bug reports"),
    "Solo_GuideDescReport": (
        "네 파트너가 이상하면... 음, 그러니까, 평소보다 더 이상하면 F8을 눌러서 버그 리포트를 전송해라. 내가 직접 확인하고, 네 파트너를 "
        "조금 고쳐볼지 말지를 고려하는 걸 고민해보지.\\n\\nMade by 0xKodan",
        "If your partner acts strange... well, stranger than usual, press F8 to file a bug report. I'll look at it "
        "myself, and give serious thought to considering a minor repair.\\n\\nMade by 0xKodan"),
}

# The game's own tokens that solo play words its own way: solo_session_<language>.txt, which the plugin puts over the
# game's text only while solo play is on and takes back off when it ends (LangSolo). Never in TOKENS: those load at
# start-up for the whole game run, and an ordinary co-op game would show solo play's words.
SESSION_TOKENS = {
    # pause menu > Go to Calibration Course, its confirmation: entering calibration resets the whole Play Solo run
    # (solo/progress.nut SoloProgressNewRun)
    "Portal2UI_GoToCalibrationConfMsg": (
        "파트너와 본인을 보정 코스로 이동하시겠습니까?\\n진입하는 순간 홀로 플레이의 진행 상황이 모두 초기화됩니다.",
        "Are you sure you want to take you and your partner to the Calibration Course?\\nAll Play Solo progress will be reset the moment you enter it."),
}

# file language -> column (Steam calls Korean "koreana"; the game ships both names)
FILES = {"english": 1, "korean": 0, "koreana": 0}


def write(name, tokens, lang, col):
    lines = ['"lang"', "{", '"Language" "%s"' % lang, '"Tokens"', "{"]
    for tok, texts in tokens.items():
        text = texts[col].replace('"', '\\"')
        lines.append('"%s" "%s"' % (tok, text))
    lines += ["}", "}", ""]
    path = os.path.join(OUT, "%s_%s.txt" % (name, lang))
    with open(path, "w", encoding="utf-16", newline="\r\n") as f:   # utf-16 = LE with a BOM on Windows
        f.write("\n".join(lines))
    print("wrote", path)


def main():
    os.makedirs(OUT, exist_ok=True)
    for lang, col in FILES.items():
        write("solo", TOKENS, lang, col)
        write("solo_session", SESSION_TOKENS, lang, col)


if __name__ == "__main__":
    main()
