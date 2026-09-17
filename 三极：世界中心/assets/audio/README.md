# 程序合成音效

本目录 WAV 由 tools/make_audio.py 用正弦扫频、包络噪声确定性合成（22050 Hz 16-bit 单声道），不含任何第三方音频素材。重新生成：运行该脚本即可覆盖同名文件。

scripts/rts/audio.gd 在运行时以 AudioStreamWAV.load_from_file 加载，不经过编辑器导入管线。
