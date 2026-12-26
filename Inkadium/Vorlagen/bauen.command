#!/bin/bash
# Baut das Werkzeug immer mit den aktuellen App-Quellen, damit beim Speichern keine neuen Felder verloren gehen.
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p ../../work
swiftc -swift-version 5 -parse-as-library -num-threads 8 -module-cache-path ../../work/inkcache ../Sources/Inkadium/{Backup,BookSync,Brushes,BrushTexture,Canvas,Content,CourseModel,CourseSync,CourseTasks,Crop,Drawing,Editing,Extras,Formula,Handwriting,Heading,Helpers,Import,Inline,Laser,Lesson,LibraryWriter,Mac,Media,Model,Polygons,Render,School,Speech,Stickers,Storage,Study,SyncModel,TextBlock,Transform,Tree}.swift Zeichnen.swift Motive.swift Vorlagen.swift Haupt.swift -o Einspielen
