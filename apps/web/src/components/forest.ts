import { camera, canopyDepth, projectWindow, view, waterLevel } from "./river";
import { batches, visibleRanges } from "./visibility";
import { forest } from "./terrain";
function drawForest(canvas: OffscreenCanvas) {
  const gl = canvas.getContext("webgl2", { alpha: true, antialias: true });
  if (!gl) return;
  const program = gl.createProgram();
  if (!program) return;
  function shader(type: number, source: string) {
    if (!gl || !program) return;
    const s = gl.createShader(type);
    if (!s) return;
    gl.shaderSource(s, source);
    gl.compileShader(s);
    gl.attachShader(program, s);
    gl.deleteShader(s);
  }
  shader(
    gl.VERTEX_SHADER,
    `#version 300 es
    layout(location=0) in vec3 pos;
    layout(location=1) in vec3 color;
    uniform vec3 eye;
    uniform float seconds;
    uniform vec3 lens;
    uniform bool mirror;
    uniform highp int material;
    uniform float nearPlane;
    out vec3 rgb;
    out vec3 world;
    void main(){
      if(material==4){
        vec2 p=vec2(gl_VertexID==1?3.:-1.,gl_VertexID==2?3.:-1.);
        gl_Position=vec4(p,.99999,1.);
        world=vec3(p/lens.xy,1.);
        rgb=vec3(0.);
        return;
      }
      world=pos;
      // A passing camera bends each spray around its own stalk. The tips
      // yield first and travel in an arc away from the lens.
      if(material==5 || material==6){
        float side=material==5?-1.:1.;
        float reach=2.8-side*pos.x;
        float tip=smoothstep(0.,3.,reach);
        float push=smoothstep(0.,2.85+.23*side,eye.z+.08*tip);
        float angle=(.65+.47*tip)*push;
        float dz=pos.z-.45;
        world.x=side*(2.8-reach*cos(angle)+dz*sin(angle));
        world.z=.45+reach*sin(angle)+dz*cos(angle);
        world.y+=.14*pos.y*push*tip;
      }
      vec3 p=world-eye;
      // Flex the upper canopy in the same breeze in both render passes.
      if(material==0 && pos.z<43. && pos.y>2.){
        p.x+=.018*(pos.y-2.)*sin(.85*seconds+pos.z*.54+pos.x*.35);
      }
      if(mirror) p.y=2.*${waterLevel}-world.y-eye.y;
      float x=cos(lens.z)*p.x-sin(lens.z)*p.z;
      float z=sin(lens.z)*p.x+cos(lens.z)*p.z;
      gl_Position=vec4(x*lens.x,p.y*lens.y,z-2.*nearPlane,z);
      rgb=color;
      if(material==2) return;

      // Sunlight falls in patches that stay with the trees as the camera passes.
      vec2 canopy=world.xz-world.y*vec2(.16,1.7);
      float patchLight=sin(canopy.x*1.9+sin(canopy.y*.9)) + sin(canopy.y*1.4+canopy.x*.69);
      float light=smoothstep(.1,1.95,patchLight);
      rgb+=vec3(.17,.118,.058)*light*smoothstep(.12,.46,color.g);
      // Lower, denser mist over the river. Reflect the same lit points in the water.
      float low=1.-smoothstep(-2.,5.,world.y);
      float depth=length(world-eye);
      float haze=1.-exp(-depth*(.027+.015*low));
      vec3 air=mix(vec3(.99,.806,.705),vec3(.73,.825,.768),low);
      rgb=mix(rgb,air,haze*.83);
    }`,
  );
  shader(
    gl.FRAGMENT_SHADER,
    `#version 300 es
    precision highp float;
    in vec3 rgb;
    in vec3 world;
    uniform vec3 lens;
    uniform bool mirror;
    uniform float seconds;
    uniform vec2 resolution;
    uniform highp int material;
    uniform sampler2D reflection;
    uniform vec2 corner;
    out vec4 paint;
    void shade(){
      if(material==4){
        vec3 ray=normalize(world);
        float h=mirror?-ray.y:ray.y;
        // Use the world direction so the ribbons of cloud follow the horizon.
        float azimuth=atan(world.x,1.)+lens.z;
        float cloud=h+.022*sin(azimuth*6.)+.011*sin(azimuth*17.+h*12.);
        vec3 sky=mix(vec3(1.,.85,.72),vec3(.62,.79,.78),smoothstep(.24,.7,h));
        sky=mix(sky,vec3(1.,.76,.67),.6*exp(-abs(cloud-.51)*33.));
        sky=mix(sky,vec3(1.,.94,.82),.64*exp(-abs(cloud-.42)*44.));
        vec3 sun=normalize(vec3(.09,.585,1.));
        vec3 direction=vec3(sin(azimuth)*length(ray.xz),h,cos(azimuth)*length(ray.xz));
        float d=distance(direction,sun);
        sky=mix(sky,vec3(1.,.855,.638),.94*exp(-d*5.));
        paint=vec4(mix(sky,vec3(1.,.97,.83),1.-smoothstep(.047,.053,d)),1.);
        return;
      }
      if(world.y<${waterLevel}-.001) discard;
      if(material==2){
        // Wave crests live on the surface. Only the current moves their phase.
        vec2 p=world.xz;
        float wave=sin(p.y*12.+seconds*2.4+sin(p.x*3.2))+.46*sin(p.y*24.-p.x*2.+seconds*1.7);
        vec2 uv=gl_FragCoord.xy/resolution;
        vec3 reflected=texture(reflection,uv+vec2(.001,.006)*wave).rgb;
        float light=smoothstep(.0,2.4,rgb.x);
        vec3 water=mix(vec3(.14,.335,.304),vec3(.56,.745,.683),light);
        water=mix(water,reflected,.55);
        float glint=exp(-abs(p.x-.09*p.y+.2*wave)*1.3)*light;
        water=mix(water,vec3(1.,.83,.65),glint*.55);
        float crest=smoothstep(1.21,1.42,wave)*smoothstep(.2,.95,sin(p.x*6.-p.y*2.));
        float foam=1.-smoothstep(.015,.075+.025*wave,rgb.x);
        foam+=1.-smoothstep(.55,1.45+.15*wave,length((p-vec2(5.26,41.9))*vec2(.46,1.)));
        paint=vec4(water+vec3(.36,.31,.21)*(crest*(.6+glint)+.42*foam),1.);
      }else if(material==1){
        float lane=floor(world.x*10.);
        float flight=sqrt(max(0.,3.75-world.y));
        float streak=smoothstep(.6,.99,sin(flight*6.-seconds*7.+sin(lane*23.)*5.));
        paint=vec4(rgb+vec3(.08)*streak,1.);
      }else paint=vec4(rgb,1.);
    }
    // Round the scene's corners in the image itself, in device pixels, so
    // they stay circular on screen however the canvas is stretched.
    float cover(){
      if(mirror || corner.x<=0.) return 1.;
      vec2 q=(abs(gl_FragCoord.xy-.5*resolution)-.5*resolution+corner)/corner;
      // Only the corner squares soften. Elsewhere a tiny radius would
      // otherwise fade the whole frame.
      if(q.x<=0. || q.y<=0.) return 1.;
      return clamp(.5-(length(q)-1.)*min(corner.x,corner.y),0.,1.);
    }
    void main(){
      float c=cover();
      if(c<=0.) discard;
      shade();
      paint*=c;
    }`,
  );
  gl.linkProgram(program);
  // Build the river while the graphics driver links the shaders.
  const { data, indices, fallsStart, treesStart, entrance, waterStart } =
    forest();
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
    console.error(
      gl.getProgramInfoLog(program),
      gl
        .getAttachedShaders(program)
        ?.map((s) => gl.getShaderInfoLog(s))
        .join(" "),
    );
    return;
  }
  gl.useProgram(program);
  const count = indices.length;
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ELEMENT_ARRAY_BUFFER, indices, gl.STATIC_DRAW);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, data, gl.STATIC_DRAW);
  for (let i = 0; i < 2; i++) {
    gl.enableVertexAttribArray(i);
    gl.vertexAttribPointer(i, 3, gl.FLOAT, false, 24, 12 * i);
  }
  gl.enable(gl.DEPTH_TEST);
  const uniform = (name: string) => gl.getUniformLocation(program, name);
  const eye = uniform("eye"),
    lens = uniform("lens"),
    mirror = uniform("mirror"),
    material = uniform("material"),
    seconds = uniform("seconds"),
    resolution = uniform("resolution"),
    corner = uniform("corner");
  const nearPlane = uniform("nearPlane");
  const land = batches(data, indices, 0, fallsStart);
  const trees = batches(data, indices, treesStart, entrance[0]);
  const triangles = (first: number, n: number) =>
    gl.drawElements(
      gl.TRIANGLES,
      n,
      gl.UNSIGNED_INT,
      first * Uint32Array.BYTES_PER_ELEMENT,
    );
  const reflection = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, reflection);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  let previous = 0;
  let slowFrames = 0;
  // The batch bounds include the full sway of the canopy. At the last
  // camera position, culling and projection stay valid until the next resize.
  let clearing:
    | {
        pose: ReturnType<typeof camera>;
        win: ReturnType<typeof projectWindow>;
        ranges: [number, number][];
      }
    | undefined;
  return ({
    time,
    width,
    height,
    dpr,
    windowWidth,
    radius,
    refresh,
  }: Frame) => {
    const settled = time >= 9000;
    // Only lower the scenery resolution after sustained slow frames. Keep
    // it stable through the rest of the flight and land at full resolution.
    if (time <= previous) slowFrames = 0;
    if (!settled && slowFrames < 4)
      slowFrames = time - previous > 45 ? slowFrames + 1 : 0;
    previous = time;
    const budget = !settled && slowFrames >= 4 ? 540000 : 1600000;
    const ratio = Math.min(
      dpr,
      1.25,
      1480 / width,
      Math.sqrt(budget / (width * height)),
    );
    const w = Math.round(width * ratio),
      h = Math.round(height * ratio);
    if (!w || !h) return;
    if (
      canvas.width === 1 ||
      ((time < 4900 || time >= 9000) &&
        (canvas.width !== w || canvas.height !== h))
    ) {
      refresh = true;
      canvas.width = w;
      canvas.height = h;
      gl.texImage2D(
        gl.TEXTURE_2D,
        0,
        gl.RGBA,
        w >> 1,
        h >> 1,
        0,
        gl.RGBA,
        gl.UNSIGNED_BYTE,
        null,
      );
    }
    if (!settled || refresh) clearing = undefined;
    const renderBoth = !clearing;
    const aspect = width / height;
    const pose = clearing?.pose ?? camera(time),
      win = clearing?.win ?? projectWindow(pose, aspect);
    const plane = canopyDepth(win.depth);
    if (renderBoth) {
      // A short, wide viewport must not make the distant window wider than the bend.
      const limit = windowWidth
        ? Math.min(1, (height * 1.35) / windowWidth)
        : 1;
      win.scale *=
        limit + (1 - limit) * Math.min(1, Math.max(0, (pose.z - 16) / 8));
      gl.uniform3f(eye, pose.x, pose.y, pose.z);
      gl.uniform3f(lens, (view * height) / width, view, pose.yaw);
      gl.uniform2f(resolution, canvas.width, canvas.height);
      if (settled) {
        const ranges: [number, number][] = [];
        for (const groups of [trees, land])
          visibleRanges(
            groups,
            pose,
            aspect,
            plane,
            Infinity,
            false,
            (start, size) => ranges.push([start, size]),
          );
        clearing = { pose, win, ranges };
      }
    }
    gl.uniform1f(seconds, time / 1000);
    // The canvas keeps its size through the flight and is stretched to the
    // visible bounds, so each axis has its own scale.
    gl.uniform2f(
      corner,
      (radius * canvas.width) / width,
      (radius * canvas.height) / height,
    );
    const draw = (near: number, far: number, reflecting: boolean) => {
      gl.uniform1i(mirror, +reflecting);
      gl.uniform1f(nearPlane, near);
      gl.clearDepth(1 - near / far);
      gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
      gl.uniform1i(material, 0);
      if (clearing && !reflecting && far === Infinity) {
        for (const [start, size] of clearing.ranges) triangles(start, size);
      } else {
        visibleRanges(trees, pose, aspect, near, far, reflecting, triangles);
        visibleRanges(land, pose, aspect, near, far, reflecting, triangles);
      }
      // The entrance leaves bend out of their original bounds, but never
      // reach beyond the first few metres of the river.
      if (pose.z < 7 && near < 7) {
        gl.uniform1i(material, 5);
        triangles(entrance[0], entrance[1] - entrance[0]);
        gl.uniform1i(material, 6);
        triangles(entrance[1], waterStart - entrance[1]);
      }
      if (far === Infinity) {
        gl.uniform1i(material, 1);
        triangles(fallsStart, treesStart - fallsStart);
        gl.uniform1i(material, 4);
        // The sky uses gl_VertexID directly, outside the indexed mesh.
        gl.drawArrays(gl.TRIANGLES, 0, 3);
      }
      if (!reflecting && (!settled || far === Infinity)) {
        gl.uniform1i(material, 2);
        triangles(waterStart, count - waterStart);
      }
    };
    gl.clearColor(0, 0, 0, 0);
    // Once the viewpoint is fixed the wave shader can reuse the reflection.
    if (renderBoth) {
      gl.viewport(0, 0, canvas.width >> 1, canvas.height >> 1);
      // Only the lower half can reflect in the river. Leave room for ripples.
      gl.enable(gl.SCISSOR_TEST);
      const rows = Math.ceil(canvas.height * 0.26);
      gl.scissor(0, 0, canvas.width >> 1, rows);
      draw(0.07, Infinity, true);
      gl.disable(gl.SCISSOR_TEST);
      gl.copyTexSubImage2D(
        gl.TEXTURE_2D,
        0,
        0,
        0,
        0,
        0,
        canvas.width >> 1,
        rows,
      );
    }
    gl.viewport(0, 0, canvas.width, canvas.height);
    // Both passes share a lens, independent of the shape of each device.
    draw(plane, Infinity, false);
    const image = canvas.transferToImageBitmap();
    let leaves: ImageBitmap | undefined;
    if (renderBoth) {
      draw(0.07, plane, false);
      leaves = canvas.transferToImageBitmap();
    }
    return { image, leaves, win, time };
  };
}

type Frame = {
  time: number;
  refresh: boolean;
  width: number;
  height: number;
  dpr: number;
  windowWidth: number;
  radius: number;
};
const surface = new OffscreenCanvas(1, 1);
const render = drawForest(surface);
surface.addEventListener("webglcontextlost", () =>
  self.postMessage("unavailable"),
);
self.onmessage = ({ data }: MessageEvent<Frame>) => {
  const frame = render?.(data);
  if (frame)
    self.postMessage(frame, {
      transfer: frame.leaves ? [frame.image, frame.leaves] : [frame.image],
    });
  else self.postMessage("unavailable");
};
self.postMessage(render ? "ready" : "unavailable");
