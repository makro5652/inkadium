#!/bin/bash
set -eu
cd "$(dirname "$0")/.."
mkdir -p ../../work
swiftc -j 4 -swift-version 5 -parse-as-library -module-cache-path ../../work/inkcache Sources/Inkadium/{Model,Tree,School,SyncModel,BookSync,CourseModel,CourseSync,CourseSource,CourseTasks,Grading,LibraryWriter,Formula,Brushes,BrushTexture,BrushLibrary,Layers,Guides,ColorTools,Laser,Canvas,Mac,Import,Render,Tape,Lesson,Extras,Transform,Study,Drawing,Media,Attachments,Documents,DocumentExport,Content,Polygons,Editing,Inline,Helpers,Heading,TextBlock,Stickers,Crop,Handwriting,Speech,Backup,Storage,NewPages}.swift Tests/BackupTest.swift -o ../../work/BackupTest
../../work/BackupTest
