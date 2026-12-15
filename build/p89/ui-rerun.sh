#!/bin/zsh
# Pass 89e: the four UI tests that failed on 27.3, again, after the test fixes (app window, minimized tab bar).
cd /Users/shashankpandya/Developer/podskipper || exit 1
for spec in "testPassTwelve iphone p89e3-iphone-twelve" "testAccessibleModelsAndSound iphone p89e3-iphone-a11y" \
            "testVideoPlayer ipad p89e3-ipad-video" "testPass89KeyboardCommands ipad p89e3-ipad-keys"; do
  zsh build/p89/ui-one.sh ${=spec}
done
echo "== ui-rerun done $(date '+%T')"
