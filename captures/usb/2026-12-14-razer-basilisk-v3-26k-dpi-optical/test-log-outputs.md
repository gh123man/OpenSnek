DPI stages:
Stage 3 DPI change from 1500 to 1300 - PASS

log:
1797296215.045 [WARN] [DPITrace] projectSelectedActiveOnboardProfileState start role=app pid=59995 device=1532:0099:01141000:usb state={activeProfile=1 profileCount=5 liveDPI=1500 stageActive=3 values=400,800,1500,3200,6400 pairs=400,800,1500,3200,6400} snapshot={profile=1 name=Profile 1 dpiCount=5 dpiActive=3 dpiPairs=400,800,1500,3200,6400 stageIDs=01,02,03,04,05} visible={selectedProfile=1 selectedName=Profile 1 inventoryActive=1 editorCount=5 editorActive=3 editorPairs=400,800,1500,3200,6400} source=updateOnboardProfile projectedDPI=1500 projectedStages=400,800,1500,3200,6400 projectedActive=3

1797296347.365 [WARN] [DPITrace] backend passiveDpi merged device=1532:0099:01141000:usb dpi=1300x1300 previous={activeProfile=1 profileCount=5 liveDPI=1300 stageActive=3 values=400,800,1300,3200,6400 pairs=400,800,1300,3200,6400} updated={activeProfile=1 profileCount=5 liveDPI=1300 stageActive=3 values=400,800,1300,3200,6400 pairs=400,800,1300,3200,6400}

Stage 3 DPI change from 1300 to 1500 - PASS

log:
1797296751.156 [WARN] [DPITrace] projectSelectedActiveOnboardProfileState start role=app pid=59995 device=1532:0099:01141000:usb state={activeProfile=1 profileCount=5 liveDPI=1300 stageActive=3 values=400,800,1300,3200,6400 pairs=400,800,1300,3200,6400} snapshot={profile=1 name=Profile 1 dpiCount=5 dpiActive=3 dpiPairs=400,800,1500,3200,6400 stageIDs=01,02,03,04,05} visible={selectedProfile=1 selectedName=Profile 1 inventoryActive=1 editorCount=5 editorActive=3 editorPairs=400,800,1500,3200,6400} source=updateOnboardProfile projectedDPI=1500 projectedStages=400,800,1500,3200,6400 projectedActive=3

1797296751.156 [WARN] [DPITrace] projectSelectedActiveOnboardProfileState end role=app pid=59995 device=1532:0099:01141000:usb state={activeProfile=1 profileCount=5 liveDPI=1500 stageActive=3 values=400,800,1500,3200,6400 pairs=400,800,1500,3200,6400} snapshot={profile=1 name=Profile 1 dpiCount=5 dpiActive=3 dpiPairs=400,800,1500,3200,6400 stageIDs=01,02,03,04,05} visible={selectedProfile=1 selectedName=Profile 1 inventoryActive=1 editorCount=5 editorActive=3 editorPairs=400,800,1500,3200,6400} source=updateOnboardProfile

## Follow-up USB report at 1500 DPI

[KokaneeYYZ supplied this later report on PR #171](https://github.com/gh123man/OpenSnek/pull/171#issuecomment-7735779650).

```text
1797339426.894 [WARN] [DPITrace] backend passiveDpi merged device=1532:0099:01141000:usb dpi=1500x1500 previous={activeProfile=1 profileCount=5 liveDPI=1500x1300 stageActive=3 values=400,800,1500,3200,6400 pairs=400,800,1500x1300,3200,6400} updated={activeProfile=1 profileCount=5 liveDPI=1500 stageActive=3 values=400,800,1500,3200,6400 pairs=400,800,1500,3200,6400}
```
