# vobsub2srt as nixpkgs builds it cannot find its language data
# ("Failed loading language 'eng'"): it looks in
# /usr/share/tesseract-ocr/tessdata. The wrapper names the data of
# the tesseract 3 it links; a --tesseract-data given by hand comes
# later on the command line (2026-11-25)
{ pkgs }:

pkgs.symlinkJoin {
  name = "vobsub2srt-with-tessdata";
  paths = [ pkgs.vobsub2srt ];
  nativeBuildInputs = [ pkgs.makeWrapper ];
  postBuild = ''
    wrapProgram $out/bin/vobsub2srt \
      --add-flags "--tesseract-data ${pkgs.tesseract3}/share/tessdata"
  '';
}
