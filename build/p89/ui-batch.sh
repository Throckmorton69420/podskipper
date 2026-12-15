#!/bin/zsh
# Pass 89e: the UI tests the Mac work touches, on the 27.3 simulators, one after another, then the unit suite.
cd /Users/shashankpandya/Developer/podskipper || exit 1
for spec in "testPass89CardMenuAndSidebar ipad p89e-ipad-card" "testPass89KeyboardCommands ipad p89e-ipad-keys" \
            "testVideoPlayer ipad p89e-ipad-video" "testPass89KeyboardCommands iphone p89e-iphone-keys" \
            "testVideoPlayer iphone p89e-iphone-video" "testPassTwelve iphone p89e-iphone-twelve" \
            "testAccessibleModelsAndSound iphone p89e-iphone-a11y"; do
  zsh build/p89/ui-one.sh ${=spec}
done
zsh build/p89/unit-full.sh
echo "== ui-batch done $(date '+%T')"
