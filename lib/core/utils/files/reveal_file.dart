import 'dart:io';

/// Shows [path] in the system file manager: selected in Finder or
/// Explorer; on Linux, where there's no common way to select a file, its
/// folder is opened.
void revealFile(String path) {
  if (Platform.isMacOS) {
    Process.run('open', ['-R', path]);
  } else if (Platform.isWindows) {
    Process.run('explorer', ['/select,$path']);
  } else {
    Process.run('xdg-open', [File(path).parent.path]);
  }
}
