import { camera, projectWindow, view, waterLevel } from "./river";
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
    uniform vec4 windowRect;
    uniform float windowDepth;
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
      if(material==3){
        vec2 corner=vec2(gl_VertexID==1 || gl_VertexID==3 ? 1.:-1.,gl_VertexID>=2 ? 1.:-1.);
        vec2 xy=windowRect.xy+corner*windowRect.zw;
        gl_Position=vec4(xy,1.-.14/windowDepth,1.);
        world=vec3(corner,0.);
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
      gl_Position=vec4(x*lens.x,p.y*lens.y,z-.14,z);
      rgb=material==2 ? color : mix(color,vec3(.54,.76,.56),smoothstep(4.,66.,z)*.54);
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
    uniform vec4 windowRect;
    uniform float radius;
    out vec4 paint;
    void main(){
      if(material==4){
        vec3 ray=normalize(world);
        float h=mirror?-ray.y:ray.y;
        vec3 sky=mix(vec3(1.,.96,.76),vec3(.48,.79,.755),smoothstep(.06,.66,h));
        vec3 sun=normalize(vec3(.09,.585,1.));
        float z=sun.x*sin(lens.z)+sun.z*cos(lens.z);
        vec2 disk=vec2(sun.x*cos(lens.z)-sun.z*sin(lens.z),sun.y)/z;
        float d=distance(disk,vec2(world.x,mirror?-world.y:world.y));
        sky=mix(sky,vec3(1.,.98,.8),.85*exp(-d*6.));
        paint=vec4(mix(sky,vec3(1.,1.,.9),1.-smoothstep(.073,.077,d)),1.);
        return;
      }
      if(material==3){
        vec2 q=(abs(world.xy)-1.)*windowRect.zw*resolution*.5+radius;
        if(length(max(q,0.))>radius)discard;
        paint=vec4(0.);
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
        vec3 water=mix(vec3(.095,.34,.27),vec3(.35,.69,.56),light);
        water=mix(water,reflected,.38);
        float crest=smoothstep(1.21,1.42,wave)*smoothstep(.2,.95,sin(p.x*6.-p.y*2.));
        float foam=1.-smoothstep(.015,.075+.025*wave,rgb.x);
        foam+=1.-smoothstep(.55,1.45+.15*wave,length((p-vec2(5.26,41.9))*vec2(.46,1.)));
        paint=vec4(water+vec3(.28,.31,.23)*(crest+.45*foam),1.);
      }else if(material==1){
        float lane=floor(world.x*10.);
        float flight=sqrt(max(0.,3.75-world.y));
        float streak=smoothstep(.6,.99,sin(flight*6.-seconds*7.+sin(lane*23.)*5.));
        paint=vec4(rgb+vec3(.08)*streak,1.);
      }else paint=vec4(rgb,1.);
    }`,
  );
  gl.linkProgram(program);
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
  const { data, fallsStart, treesStart, entrance, waterStart } = forest();
  const count = data.length / 6;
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
    resolution = uniform("resolution");
  const rect = uniform("windowRect"),
    depth = uniform("windowDepth"),
    radius = uniform("radius");
  const reflection = gl.createTexture();
  gl.bindTexture(gl.TEXTURE_2D, reflection);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_MIN_FILTER, gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_S, gl.CLAMP_TO_EDGE);
  gl.texParameteri(gl.TEXTURE_2D, gl.TEXTURE_WRAP_T, gl.CLAMP_TO_EDGE);
  const scene = () => {
    gl.uniform1i(material, 4);
    gl.drawArrays(gl.TRIANGLES, 0, 3);
    gl.uniform1i(material, 0);
    gl.drawArrays(gl.TRIANGLES, 0, fallsStart);
    gl.drawArrays(gl.TRIANGLES, treesStart, entrance[0] - treesStart);
    gl.uniform1i(material, 5);
    gl.drawArrays(gl.TRIANGLES, entrance[0], entrance[1] - entrance[0]);
    gl.uniform1i(material, 6);
    gl.drawArrays(gl.TRIANGLES, entrance[1], waterStart - entrance[1]);
    gl.uniform1i(material, 1);
    gl.drawArrays(gl.TRIANGLES, fallsStart, treesStart - fallsStart);
  };
  return ({
    time,
    width,
    height,
    dpr,
    windowWidth,
    windowHeight,
    corner,
  }: Frame) => {
    const ratio = Math.min(dpr, 1.25, 1480 / width);
    const w = Math.round(width * ratio),
      h = Math.round(height * ratio);
    if (!w || !h) return;
    if (
      canvas.width === 1 ||
      ((time < 4900 || time >= 9000) &&
        (canvas.width !== w || canvas.height !== h))
    ) {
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
    const pose = camera(time),
      win = projectWindow(pose, width / height);
    // A short, wide viewport must not make the distant window wider than the bend.
    const limit = Math.min(1, (height * 1.35) / windowWidth);
    win.scale *=
      limit + (1 - limit) * Math.min(1, Math.max(0, (pose.z - 16) / 8));
    gl.uniform3f(eye, pose.x, pose.y, pose.z);
    gl.uniform3f(lens, (view * height) / width, view, pose.yaw);
    gl.uniform1f(seconds, time / 1000);
    gl.uniform2f(resolution, canvas.width, canvas.height);
    // Reflect the same terrain and trees across the water at half resolution.
    gl.viewport(0, 0, canvas.width >> 1, canvas.height >> 1);
    gl.uniform1i(mirror, 1);
    gl.clearColor(0.78, 0.9, 0.72, 1);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    scene();
    gl.copyTexSubImage2D(
      gl.TEXTURE_2D,
      0,
      0,
      0,
      0,
      0,
      canvas.width >> 1,
      canvas.height >> 1,
    );
    gl.viewport(0, 0, canvas.width, canvas.height);
    gl.uniform1i(mirror, 0);
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT | gl.DEPTH_BUFFER_BIT);
    scene();
    gl.uniform1i(material, 2);
    gl.drawArrays(gl.TRIANGLES, waterStart, count - waterStart);
    // Leave the live window visible only where nothing closer blocks it.
    gl.uniform1i(material, 3);
    gl.uniform4f(
      rect,
      win.x * 2,
      -win.y * 2,
      (win.scale * windowWidth) / width,
      (win.scale * windowHeight) / height,
    );
    gl.uniform1f(depth, win.depth);
    gl.uniform1f(radius, (corner * win.scale * canvas.width) / width);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
    return { image: canvas.transferToImageBitmap(), win, time };
  };
}

type Frame = {
  time: number;
  width: number;
  height: number;
  dpr: number;
  windowWidth: number;
  windowHeight: number;
  corner: number;
};
const surface = new OffscreenCanvas(1, 1);
const render = drawForest(surface);
surface.addEventListener("webglcontextlost", () =>
  self.postMessage("unavailable"),
);
self.onmessage = ({ data }: MessageEvent<Frame>) => {
  const frame = render?.(data);
  if (frame) self.postMessage(frame, { transfer: [frame.image] });
  else self.postMessage("unavailable");
};
self.postMessage(render ? "ready" : "unavailable");
