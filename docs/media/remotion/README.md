# Edit the Xcode demo

Install the pinned dependencies and open the composition in Remotion Studio.

```sh
npm ci
npm run studio
```

The [composition](src/index.tsx) crops the [screen recording](public/xcode-recording.mp4) into synchronized views of the editor and Simulator. The recording shows the Simulator update near 8.97 seconds. The composition speeds up typing and switches back to the recorded speed before the reload.

Render the MP4 and regenerate the README preview.

```sh
npm run render
ffmpeg -y -i ../hotreloadkit-xcode.mp4 \
  -lavfi 'fps=12,scale=960:-2:flags=lanczos,split[a][b];[a]palettegen=max_colors=192:stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=3:diff_mode=rectangle' \
  -loop 0 ../hotreloadkit-xcode.gif
```
