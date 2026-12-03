import React from "react";
import {
  AbsoluteFill,
  Composition,
  Img,
  OffthreadVideo,
  Sequence,
  interpolate,
  registerRoot,
  spring,
  staticFile,
  useCurrentFrame,
} from "remotion";
import logo from "../../hotreloadkit-logo.png";

const fps = 30;
const footage = staticFile("xcode-recording.mp4");
const sourceWidth = 2002;
const sourceHeight = 1804;
const typingStart = 45;
const typingFrames = 84;
const typingRate = 2.25;
const normalStart = typingStart + typingFrames * typingRate;
const saveCue = typingFrames + 11;
const recordedReloadFrame = 269;
const reloadAt = typingFrames + recordedReloadFrame - normalStart;
const duration = 210;
const springConfig = {damping: 25, stiffness: 165};

const ink = "#171B37";
const indigo = "#4049A6";
const blue = "#B6C8DF";

type Crop = { x: number; y: number; width: number; height: number };

function RecordingCrop({crop, width}: {crop: Crop; width: number}) {
  const scale = width / crop.width;
  const style: React.CSSProperties = {
    position: "absolute",
    left: -crop.x * scale,
    top: -crop.y * scale,
    width: sourceWidth * scale,
    height: sourceHeight * scale,
    maxWidth: "none",
    maxHeight: "none",
  };

  return (
    <div style={{position: "relative", width, height: crop.height * scale, overflow: "hidden"}}>
      <Sequence layout="none" durationInFrames={typingFrames} name="Typing">
        <OffthreadVideo src={footage} trimBefore={typingStart} playbackRate={typingRate} muted style={style} />
      </Sequence>
      <Sequence layout="none" from={typingFrames} name="Save and reload">
        <OffthreadVideo src={footage} trimBefore={normalStart} muted style={style} />
      </Sequence>
    </div>
  );
}

function HotReloadKitXcode() {
  const frame = useCurrentFrame();
  const reloaded = frame >= reloadAt;
  const enter = spring({frame, fps, config: springConfig});
  const reload = spring({frame: frame - reloadAt, fps, config: springConfig});
  const savePulse = interpolate(frame, [saveCue, saveCue + 5, saveCue + 17], [0, 1, 0], {
    extrapolateLeft: "clamp",
    extrapolateRight: "clamp",
  });
  const activeStep = reloaded ? 2 : frame >= saveCue ? 1 : 0;

  return (
    <AbsoluteFill style={{background: "#EDF2F8", color: ink, fontFamily: "-apple-system, BlinkMacSystemFont, sans-serif"}}>
      <section style={{position: "absolute", top: 70, left: 94, width: 1070}}>
        <div style={{display: "flex", alignItems: "center", gap: 13, fontSize: 34, letterSpacing: -1, fontWeight: 700}}>
          <Img src={logo} style={{width: 61, height: 61}} />
          HotReloadKit
        </div>
        <h1 style={{fontSize: 73, letterSpacing: -4.2, lineHeight: 1.03, margin: "24px 0 29px", fontWeight: 740}}>
          Edit in Xcode. See it live.
        </h1>
        <div style={{display: "flex", alignItems: "center", gap: 12, marginBottom: 27}}>
          {["Edit Swift", "⌘S to save", "Reload in place"].map((step, index) => (
            <span key={step} style={{
              fontSize: 24,
              fontWeight: 650,
              padding: "12px 19px",
              borderRadius: 10,
              color: index === activeStep ? "#fff" : ink,
              background: index === activeStep ? indigo : "#DEE7F3",
              transform: `scale(${index === 1 ? 1 + savePulse * 0.055 : 1})`,
            }}>{step}</span>
          ))}
        </div>
        <div style={{
          borderRadius: 22,
          overflow: "hidden",
          position: "relative",
          background: "#202124",
          boxShadow: "0 12px 30px #25294a24",
          transform: `translateY(${(1 - enter) * 20}px)`,
          opacity: 0.66 + 0.34 * enter,
        }}>
          <RecordingCrop crop={{x: 0, y: 0, width: 1168, height: 514}} width={1070} />
          <div style={{
            position: "absolute",
            top: 302,
            left: 22,
            right: 13,
            height: 37,
            border: `3px solid ${blue}`,
            borderRadius: 8,
            boxShadow: `0 0 ${savePulse * 12}px ${blue}`,
            opacity: 0.28 + savePulse * 0.72,
          }} />
        </div>
        <div style={{
          marginTop: 27,
          background: "#FAFAFA",
          border: `3px solid ${reloaded ? indigo : "#D6E0EF"}`,
          borderRadius: 17,
          display: "flex",
          alignItems: "center",
          overflow: "hidden",
          minHeight: 104,
          padding: "0 22px",
        }}>
          <div style={{color: indigo, fontWeight: 700, fontSize: 20, minWidth: 175}}>Simulator output</div>
          <div style={{transform: `translateX(${reloaded ? (1 - reload) * 8 : 0}px)`}}>
            <RecordingCrop crop={{x: 1237, y: 889, width: 697, height: 76}} width={820} />
          </div>
        </div>
      </section>

      <figure style={{position: "absolute", top: 92, right: 148, margin: 0}}>
        <div style={{
          borderRadius: 39,
          overflow: "hidden",
          background: "#202124",
          border: `3px solid ${reloaded ? indigo : blue}`,
          boxShadow: "0 20px 55px #25294a28",
          transform: `translateY(${(1 - enter) * 16}px)`,
        }}>
          <RecordingCrop crop={{x: 1194, y: 103, width: 783, height: 1591}} width={431} />
        </div>
        <figcaption style={{textAlign: "center", marginTop: 19, fontSize: 23, fontWeight: 600}}>
          iOS Simulator
        </figcaption>
      </figure>
    </AbsoluteFill>
  );
}

registerRoot(() => (
  <Composition id="HotReloadKitXcode" component={HotReloadKitXcode} width={1920} height={1080} fps={fps} durationInFrames={duration} />
));
