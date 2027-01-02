#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p ../../work/Icon.iconset ../Testmaterial
python3 - <<'PY'
import wave,struct,math
with wave.open('../Testmaterial/Testton.wav','wb') as w:
 w.setparams((1,2,44100,0,'NONE','NONE'))
 w.writeframes(b''.join(struct.pack('<h',int(2800*math.sin(2*math.pi*(330 if i<44100 else 440)*i/44100)*min(1,(i%44100)/400,(44100-i%44100)/400))) for i in range(88200)))
PY
swiftc -j 4 -module-cache-path ../../work/inkcache Sources/Inkadium/{Model,Tree,School,SyncModel,BookSync,CourseModel,CourseSync,CourseSource,CourseTasks,Grading,LibraryWriter,Formula,Brushes,BrushTexture,BrushLibrary,Layers,Guides,ColorTools,Laser,Canvas,Mac,Import,Render,Tape,Lesson,Extras,Transform,Study,Drawing,Media,Attachments,Documents,DocumentExport,Content,Polygons,Editing,Inline,Helpers,Heading,TextBlock,Stickers,Crop,Handwriting,Speech,Palette,Backup,BarLayout,Sizable,NewPages,Timers}.swift Tests/BarTests.swift Tests/Smoke.swift Tests/TextBlocks.swift Tests/BrushVariantTests.swift Tests/LayerTests.swift Tests/PenInputTests.swift Tests/BoardViewTests.swift Tests/PaperTests.swift Tests/AttachmentTests.swift Tests/TimerTests.swift -o ../../work/Smoke
../../work/Smoke
