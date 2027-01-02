#!/bin/bash
# Baut das Werkzeug mit den aktuellen App-Quellen und schreibt damit die Datei, die jede App mitbringt.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p ../../work
swiftc -swift-version 5 -parse-as-library -num-threads 8 -module-cache-path ../../work/inkcache ../Sources/Inkadium/{Attachments,Documents,DocumentExport,BrushLibrary,Layers,Guides,ColorTools,CourseSource,Palette,Backup,BookSync,Brushes,BrushTexture,Canvas,Content,CourseModel,CourseSync,CourseTasks,Crop,Drawing,Editing,Extras,Formula,Handwriting,Heading,Helpers,Import,Inline,Laser,Lesson,LibraryWriter,Mac,Media,Model,Polygons,Render,Tape,School,Speech,Stickers,Storage,Study,SyncModel,TextBlock,Transform,Tree}.swift ../Sources/Inkadium/BeigabenDatei.swift Zeichnen.swift Motive.swift Vorlagen.swift Haupt.swift -o Einspielen
./Einspielen beigaben ../Beigaben/Vorlagen.json
