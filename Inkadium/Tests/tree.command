#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p ../../work
swiftc -j 4 -module-cache-path ../../work/inkcache Sources/Inkadium/{Model,Tree,School,SyncModel,BookSync,CourseModel,CourseSync,CourseSource,CourseTasks,Grading,LibraryWriter,Formula,Brushes,BrushTexture,BrushLibrary,Layers,Guides,ColorTools,Laser,Canvas,Mac,Import,Render,Tape,Lesson,Extras,Transform,Study,Drawing,Media,Attachments,Documents,DocumentExport,Content,Polygons,Editing,Inline,Helpers,Heading,TextBlock,Backup,Stickers,Crop,Handwriting,Speech,NewPages}.swift Tests/TreeTest.swift -o ../../work/TreeTest
../../work/TreeTest
