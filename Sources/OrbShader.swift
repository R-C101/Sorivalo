// Built at runtime so a standalone swiftc release needs no Metal toolchain.
// The CPU passes uniforms and a 32-band spectrum in a single block, plus a fixed array of lava drops.
let orbShader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Params { float4 scene, levels, warm, cool, viewport; float spectrum[32]; };
    struct Raster { float4 position [[position]]; float3 n; float depth; float3 knot; };
    constant float pi = 3.14159265;

    float2 rotate2(float2 p, float a) {
        float2 v = float2(cos(a), sin(a));
        return float2(v.x*p.x - v.y*p.y, v.y*p.x + v.x*p.y);
    }

    // Surface and exact tangent gradient of a standing wave on the unit sphere.
    // Peaks emerge along the intersections of the two warped magnetic waves.
    float4 ferro(float3 d, constant Params& u) {
        float t = u.scene.y;
        float warp = 1.6 + 0.65*u.levels.z;
        float3 ks = d * 20.5 + sin(d.yzx*3.0 + t*0.87)*warp;
        float3 field = cos(ks);
        float3 terms = sin(ks);
        float s = dot(field, float3(0.1666667)) + 0.5;
        float3 ds = -0.1666667 * (20.5*terms + 3.0*warp*terms.zxy*cos(d*3.0+t*0.87));
        float a = 0.135 + u.levels.x*0.19 + u.levels.y*0.055;
        float r = 0.575 + 0.042*u.levels.y + a*s*s*s + 0.031*sin(d.y*6.0+t);
        float3 grad = 3.0*a*s*s*ds + float3(0,0.186*cos(d.y*6.0+t),0);
        float3 normal = normalize(r*d - grad + d*dot(grad,d));
        return float4(normal,r);
    }

    // A (2,3) knot. The two opposing circular harmonics form the lobes and
    // the third harmonic threads them over and under one another in depth.
    Raster trefoil(uint id, constant Params& u) {
        uint column = id % 257;
        float a = float(column) * (2*pi/256);
        float b = float(id/257) * (2*pi/32);
        float t = u.scene.y;
        float pulse = u.levels.x;
        float bass = u.levels.y;
        float mid = u.levels.z;
        float lobe = 0.245 + 0.034*mid;
        float3 center = float3(0.46*cos(2*a)+lobe*cos(a),0.46*sin(2*a)-lobe*sin(a),0.26*sin(3*a));
        float3 tangent = normalize(float3(-0.92*sin(2*a)-lobe*sin(a),0.92*cos(2*a)-lobe*cos(a),0.78*cos(3*a)));
        float3 side = normalize(float3(-tangent.y,tangent.x,0));
        float3 up = cross(tangent,side);
        // Eight columns interpolate each FFT band, including the closing seam.
        uint i = (column/8) % 32;
        float energy = mix(u.spectrum[i],u.spectrum[(i+1)%32],smoothstep(0.0,8.0,float(column%8)));
        float spin = 3*a - t*1.2 + 0.7*mid + energy*0.92;
        float3 major = cos(spin)*side + sin(spin)*up;
        float3 minor = cos(spin)*up - sin(spin)*side;
        float width = 0.073 + 0.03*bass + 0.075*energy;
        float flatten = 0.58 + 0.25*mid;
        float3 p = center * (0.97 + pulse*0.11) + width*(cos(b)*major+flatten*sin(b)*minor);
        float3 n = normalize(flatten*cos(b)*major+sin(b)*minor);
        float pitch = 0.28*sin(t*0.43) + 0.10*mid;
        float yaw = pi/2+t*0.25;
        p.yz = rotate2(p.yz,pitch);
        n.yz = rotate2(n.yz,pitch);
        p.xy = rotate2(p.xy,yaw);
        n.xy = rotate2(n.xy,yaw);
        Raster v;
        v.position = float4(p.xy,0.5-p.z*0.44,1.0);
        v.depth = p.z;
        v.n = n;
        v.knot = float3(a,b,energy);
        return v;
    }

    float3 nacre(Raster v, constant Params& u) {
        float a = v.knot.x, b = v.knot.y, energy = v.knot.z;
        float t = u.scene.y, high = u.levels.w;
        float3 n = normalize(v.n);
        float fresnel = pow(1.0-saturate(n.z),2.2);
        float facing = saturate(dot(n,normalize(float3(-0.58,0.7,0.6))));
        float phase = b*2.0 + sin(a*3.0-t)*0.6 + 0.48*energy;
        float3 shell = mix(u.cool.rgb, u.warm.rgb,0.5+0.5*cos(phase+2*a-0.55*t));
        float3 edge = mix(shell,float3(0.89,0.97,1),0.62);
        float3 body = shell*(0.21+0.67*facing+0.38*energy);
        float filament = pow(0.5+0.5*cos(phase*3),28.0);
        float sweep = pow(0.5+0.5*cos(4*a-t*4),14.0);
        float glint = pow(facing,30.0) + 0.52*pow(facing,9.0);
        float3 light = edge*(0.68*fresnel + filament*(0.34+high) + sweep*(0.35+energy));
        float occlusion = 0.44+0.61*smoothstep(-0.29,0.24,v.depth);
        return (body + light + glint*0.83)*occlusion;
    }

    // Turn the recent envelope around an axis. Increasing v points toward
    // the mouth, where the newest groove starts. The slow helical twist
    // gives the treble-sensitive facets a different phase at each height.
    float latheRadius(float v, float a, constant Params& u) {
        float age = clamp(1.0 + (1.0-v)*30.0-u.scene.w,0.0,31.0);
        uint k = min(uint(age),30u);
        float note = mix(u.spectrum[k],u.spectrum[k+1],smoothstep(0.0,1.0,age-float(k)));
        float phase = a + 1.63*v + u.scene.y*0.52;
        float shoulder = 0.31 + 0.102*cos(10.0*v-3.8) - 0.053*cos(5.8*v);
        float ribs = 0.042*cos(4.0*phase) + (0.005+0.022*u.levels.w)*cos(12.0*phase);
        return shoulder + 0.161*note + ribs + 0.097*u.levels.y + 0.067*pow(abs(2*v-1),12.0);
    }

    Raster lathe(uint id, constant Params& u) {
        float v = float(id/257)/128;
        float a = float(id%257)*(2*pi/256);
        float r = latheRadius(v,a,u);
        float drdy = (latheRadius(v+0.002,a,u)-latheRadius(v-0.002,a,u))/(0.004*1.46);
        float drda = (latheRadius(v,a+0.005,u)-latheRadius(v,a-0.005,u))/0.01;
        float3 radial = float3(cos(a),0,sin(a));
        // Leave room for a flared lip at maximum bass and tilt.
        float3 p = 0.9*(radial*r + float3(0,1.46*v-0.73,0));
        float3 n = normalize(radial - float3(-radial.z,0,radial.x)*(drda/r)-float3(0,drdy,0));
        float lean = 0.39+0.14*sin(u.scene.y*0.36);
        float tilt = -0.53+0.14*cos(u.scene.y*0.22);
        p.yz = rotate2(p.yz,lean);
        n.yz = rotate2(n.yz,lean);
        p.xy = rotate2(p.xy,tilt);
        n.xy = rotate2(n.xy,tilt);
        Raster out;
        out.position = float4(p.xy,0.5-p.z*0.44,1.0);
        out.n = n;
        out.depth = p.z;
        out.knot = float3(a,v,r);
        return out;
    }

    float4 cutGlass(Raster v, constant Params& u) {
        float a = v.knot.x, height = v.knot.y, r = v.knot.z;
        float3 n = normalize(v.n);
        float3 refl = reflect(float3(0,0,-1),n);
        float fresnel = pow(1-saturate(abs(n.z)),2.25);
        float3 dye = mix(u.cool.rgb,u.warm.rgb,smoothstep(0.08,0.89,height+0.1*sin(a*2)));
        float3 rim = mix(dye,float3(1),0.68);
        // Antialias thin engraved rings in screen space, including at grazing angles.
        float lat = height*30.0 + u.scene.w;
        float w = max(0.035,fwidth(lat));
        float d = abs(fract(lat+0.5)-0.5);
        float line = (1-smoothstep(0.025,0.053+w*0.69,d))*min(1.0,0.23/w);
        float lip = 1-smoothstep(0.002,0.01+0.02*w,min(height,1-height));
        float spec = exp(-abs(refl.x+0.42+refl.y*0.24)*17.0);
        spec += 0.7*exp(-abs(refl.x-0.71)*34.0);
        float internal = pow(0.5+0.5*sin(4.0*a+10.0*height+0.84*u.scene.y),5.0);
        float bright = 0.35+0.65*smoothstep(-0.43,0.28,v.depth);
        float3 color = dye*(0.14+0.44*internal+0.29*r+0.46*fresnel+line*0.48);
        color += rim*(spec*0.86+fresnel*0.67+line*(0.28+u.levels.w*0.58)+lip);
        float alpha = saturate(0.68+0.5*fresnel+0.3*line+0.45*spec+lip);
        return float4(color*alpha*bright,alpha);
    }

    vertex Raster orbVertex(uint id [[vertex_id]], constant Params& u [[buffer(0)]]) {
        if (u.scene.x == 5) return trefoil(id,u);
        if (u.scene.x == 6) return lathe(id,u);
        Raster v;
        v.knot = float3(0);
        if (u.scene.x == 1) {
            float lon = float(id%257) * (2*pi/256);
            float lat = float(id/257) * (pi/128) - pi/2;
            float3 d = float3(cos(lat)*sin(lon),sin(lat),cos(lat)*cos(lon));
            float4 f = ferro(d,u);
            float3 n = f.xyz;
            d.xz = rotate2(d.xz,u.scene.y*0.24);
            n.xz = rotate2(n.xz,u.scene.y*0.24);
            d.yz = rotate2(d.yz,0.5);
            n.yz = rotate2(n.yz,0.5);
            float3 p = d*f.w;
            v.position = float4(p.xy,0.5-p.z*0.44,1.0);
            v.n = n;
            v.depth = f.w;
        } else {
            float2 q = float2(id==1 ? 3 : -1, id==2 ? 3 : -1);
            v.position = float4(q,0.5,1);
            v.n = float3(q,0);
            v.depth = 0;
        }
        return v;
    }

    float3 chrome(float3 n, float r, constant Params& u) {
        float3 e = reflect(float3(0,0,-1), n);
        float horizon = e.y + 0.14*e.x;
        float3 color = mix(u.cool.rgb,u.warm.rgb,smoothstep(-0.8,0.8,e.x));
        float stripe = exp(-abs(horizon-0.32)*6.0);
        float lip = pow(1.0-saturate(n.z),3.0);
        float key = smoothstep(0.865,0.99,dot(e,normalize(float3(-0.55,0.7,0.8))));
        float strip = exp(-abs(e.x+0.28+e.y*0.38)*27.0)*smoothstep(0.05,0.5,e.y);
        float band = exp(-abs(horizon+0.57)*19.0);
        float3 outCol = color*(0.095 + stripe + band*0.86 + lip*(0.77+u.levels.w));
        outCol += float3(1.1,1.06,1.05)*(key+strip+lip*0.27);
        return outCol * (0.59+smoothstep(0.58,0.76,r)*0.65);
    }

    float3 wire(float3 p, constant Params& u) {
        p.xy = rotate2(p.xy,-0.36);
        p.yz = rotate2(p.yz,0.45*sin(u.scene.y*0.37));
        p.xz = rotate2(p.xz,u.scene.y*0.28 + u.levels.z*0.17*sin(5.0*p.y));
        float2 coord = float2(atan2(p.z,p.x)*4.0/pi, asin(clamp(p.y,-1.0,1.0))*7.0/pi);
        float2 dist = abs(fract(coord*2.0 + 0.5)-0.5);
        float2 edge = dist/max(0.002,fwidth(coord*2.0));
        float v = min(edge.x,edge.y);
        float intensity = 1.0-smoothstep(0.5,1.55,v)+0.52*exp(-v*0.47);
        return intensity*(1.0+u.levels.w*0.5)*mix(u.warm.rgb,u.cool.rgb,0.5+p.y*0.5);
    }

    // Smooth-union a projected liquid surface. Blend gradients along the
    // necks as they split so that highlights flow from one drop to another.
    float4 lava(float2 p, constant Params& u, constant float4* drops) {
        float d = 10, tint = 0, radius = 0.4;
        float2 grad = float2(0);
        for (int i=0; i<\(LavaFlow.count); ++i) {
            float4 drop = drops[i];
            float2 q = p-drop.xy;
            float r = drop.z;
            float len = max(length(q),0.0001);
            float dist = len-r;
            float k = min(0.21,r*1.45);
            if (r<0.001 || dist>d+k) continue;
            float h = saturate(0.5+0.5*(d-dist)/k);
            d = mix(d,dist,h)-k*h*(1-h);
            grad = mix(grad,q/len,h);
            tint = mix(tint,drop.w,h);
            radius = mix(radius,r,h);
        }
        float3 dye = mix(u.cool.rgb,u.warm.rgb,saturate(0.55+0.43*p.y+0.50*(tint-0.5)));
        float pixel = u.scene.z;
        float mask = 1-smoothstep(-pixel,pixel,d);
        float glow = 0.30*exp(-max(0.0,d)*10.5);
        if (mask<=0) return float4(dye*glow,glow);
        float roll = saturate(1+d/radius);
        float2 xy = grad*roll;
        float3 n = float3(xy,sqrt(saturate(1-dot(xy,xy))));
        float3 eye = reflect(float3(0,0,-1),n);
        float diffuse = saturate(0.47+dot(n,float3(-0.32,0.5,0.28)));
        float fresnel = pow(1-n.z,2.1);
        float strip = smoothstep(0.87,0.99,dot(eye,normalize(float3(-0.62,0.86,0.18))));
        float ribbon = exp(-abs(eye.y+0.58-0.24*eye.x)*21.0);
        float3 col = dye*(0.23+0.73*diffuse+0.37*roll+0.27*ribbon);
        col += mix(dye,float3(1),0.78)*(0.80*strip+0.75*fresnel+0.20*ribbon);
        col += u.warm.rgb*pow(saturate(-n.y),4.0)*0.44;
        return mix(float4(dye*glow,glow),float4(col,1),mask);
    }

    float3 streamer(float3 p, constant Params& u) {
        float radius = length(p.xy);
        float t = u.scene.y;
        float strike = u.levels.x;
        float3 lights = float3(0);
        for (int i=0;i<15;i++) {
            float phase = float(i)*2.39996;
            float z = 0.77*sin(phase*4.4+t*0.66);
            float reach = sqrt(1-z*z);
            float r = radius/reach;
            float a = phase + sin(t*0.59+phase)*0.38 + 0.18*t;
            float ripple = sin(r*9.0+t*3.4+phase)*0.085 + sin(19.0*r-t*5.1+phase)*0.048;
            ripple += 0.021*sin(65.0*r+t*7.4+phase);
            float2 q = rotate2(p.xy,a+ripple*(1.0+1.1*u.levels.z));
            float d = abs(q.y);
            float intensity = exp(-d*160.0)*(1.1+strike) + exp(-d*29.0)*0.42;
            float corona = exp(-length(float2(q.y,q.x-reach))*20.0)*2.2;
            float3 tint = mix(u.cool.rgb,u.warm.rgb,smoothstep(0.4,1.0,r));
            float arc = intensity*smoothstep(0.03,0.15,q.x)*(1-smoothstep(0.97,1.02,r));
            lights += tint*(arc+corona)*(0.6+0.45*z+0.28*u.levels.w);
        }
        float core = (0.09+0.035*strike);
        return lights + u.warm.rgb*exp(-radius*7.0)*2.4 + (1-smoothstep(core,core+0.016,radius));
    }

    // A sector contains one discharge and two forks. The cost per fragment
    // stays constant as the number of electrodes increases. Use linear noise
    // between knots so the channels bend at sharp, irregular angles.
    float arcHash(float x) {
        float f = fract(x*0.1031);
        f *= f+33.33;
        return fract(f*(f+f))*2-1;
    }

    float arcNoise(float x) {
        return mix(arcHash(floor(x)),arcHash(floor(x)+1),fract(x));
    }

    float spark(float d, float width, float pixel) {
        return (1-smoothstep(0.0,width+pixel,d))*min(1.0,width/pixel+0.34);
    }

    float3 discharge(float2 p, constant Params& u) {
        float r = length(p), t = u.scene.y, beat = u.levels.x, high = u.levels.w;
        float sectors = 12;
        float angle = (atan2(p.y,p.x)+0.16*sin(t*0.53))*sectors/(2*pi);
        float arm = floor(angle+0.5);
        int index = int(arm+sectors)%12;
        float seed = 13.7*float(index);
        float band = u.spectrum[(index*11)%32];
        float unit = (2*pi/sectors)*r;
        float sy = p.y/r;
        float origin = 0.30*rsqrt(1+4*sy*sy);
        // Fraction of the distance to the actual window boundary along
        // this ray. Works for an off-center terminal and wide monitors.
        float2 center = u.viewport.xy + float2(0,0.06/u.viewport.w);
        float2 extent = u.viewport.zw * (1-sign(p)*center);
        float2 travel = abs(p)/max(extent,float2(0.01));
        float v = max(travel.x,travel.y);
        float live = 0.5 + 0.5*arcNoise(seed*1.4+t*3.3);
        float energy = saturate(0.58*beat+0.64*band+0.25*u.levels.z+0.31*live);
        // Keep the tips at different radii in quiet passages. At full
        // charge the rectangular boundary is their only limit.
        float reach = mix(0.16 + 0.20*live, 1.17, energy);
        v = mix(min(1.2, r), v, smoothstep(0.25,0.91,energy));
        float gate = smoothstep(origin,origin+0.04,r)*(1-smoothstep(reach-0.08,reach,v));
        if (gate<=0) return float3(0);
        float channel = r + 0.19*sin(seed+t*1.8)-0.24*energy;
        float rough = arcNoise(3*channel+seed-0.58*t)*0.18;
        rough += arcNoise(8*channel+seed*3-t)*0.10;
        rough += arcNoise(21*channel+seed*5-t*2)*0.050;
        rough += arcNoise(54*channel+seed*9-t*4)*(0.018+0.022*high);
        float dx = fract(angle+0.5)-0.5;
        gate *= 1-smoothstep(0.40,0.50,abs(dx));
        float d = abs(dx-rough)*unit;
        float pixel = max(0.001,u.scene.z*1.2);
        float core = spark(d,0.002+energy*0.004,pixel);
        float halo = 0.71*exp(-d*88)+0.21*exp(-d*15);
        for (int i=0;i<3;i++) {
            float branch = 0.18 + 0.22*i + 0.056*arcHash(seed+i);
            float f = (v-branch)*3;
            float fork = (i==1 ? -1.0 : 1.0)*saturate(f)*(0.25+0.11*arcNoise(seed+channel*12-t));
            float dist = abs(dx-rough-fork)*unit;
            float fade = smoothstep(0.0,0.07,f)*(1-smoothstep(0.27,1.0,f));
            core += spark(dist,0.0017+0.001*high,pixel)*fade*0.75;
            halo += 0.45*exp(-dist*86)*fade;
        }
        float3 tint = mix(u.cool.rgb,u.warm.rgb,v);
        float3 path = mix(tint,float3(1),0.86)*core*1.7+tint*halo;
        float tip = length(float2(d,v-min(1.0,reach-0.045)));
        return (path + tint*exp(-tip*28)*1.35)*gate*(0.41+energy*0.97);
    }

    // Ray-test just the small box occupied by the toroidal terminal. Tilt the
    // local frame to reveal its inner wall and the windings under the front lip.
    float3 terminal(float2 p, float3 background, constant Params& u) {
        if (abs(p.x)>0.41 || abs(p.y)>0.24) return background;
        float3 q = float3(p,0.4);
        q.yz = rotate2(q.yz,-0.45);
        float3 direction = float3(0,-0.4349655,-0.9004471);
        float d = 1.0;
        for (int i=0;i<14;i++) {
            d = length(float2(length(q.xz)-0.294,q.y))-0.108;
            if (d < 0.001 || q.z < -0.49) break;
            q += direction*d;
        }
        if (d>0.006) return background;
        float3 n = normalize(q-float3(normalize(q.xz).x,0,normalize(q.xz).y)*0.294);
        n.yz = rotate2(n.yz,0.45);
        float3 metal = chrome(n,0.705,u);
        float charge = 0.5+0.5*cos(9*atan2(q.z,q.x)-u.scene.y*1.17);
        float corona = pow(charge,14.0)*pow(1-saturate(n.z),1.5);
        return metal + 0.12 + 0.62*u.cool.rgb*corona*(1+u.levels.x);
    }

    float4 tesla(float2 xy, constant Params& u) {
        float2 p = xy-float2(0,0.06);
        float rad = length(p);
        float3 col = 0.12*u.cool.rgb*exp(-rad*2.6);
        if (rad>0.11) col += discharge(p,u);
        // The pedestal is a stack of polished disks. Each winding follows
        // an ellipse, with the visible half projected down toward the viewer.
        float x = p.x, y = p.y;
        float foot = length(float2(x,(y+0.61)*3.2));
        if (foot < 0.30) {
            float lip = exp(-abs(foot-0.259)*78);
            col = (0.12+0.63*lip)*mix(u.cool.rgb,u.warm.rgb,0.5+1.6*x)+0.04;
        }
        if (abs(x)<0.139 && y<0.0) {
            float z = sqrt(saturate(1-x*x/(0.139*0.139)));
            float h = y+0.039*z-0.012*x;
            if (h > -0.59) {
                float wire = 0.5+0.5*cos(h*2*pi/0.024);
                float spec = exp(-abs(x+0.052)*65);
                float3 metal = mix(u.warm.rgb,u.cool.rgb,saturate(1.0+1.7*h));
                col = metal*(0.11+wire*0.62)*(0.32+0.72*z)+wire*spec*0.69;
                if (h < -0.53 || h > -0.205) col = metal*(0.12+0.42*z*z)+spec*0.52;
                col *= 1-smoothstep(-0.31,-0.12,y)*0.82;
            }
        }
        col = terminal(p,col,u);
        float body = max(float(foot<0.30 || (abs(x)<0.139 && y<0 && y>-0.6)),
                         float(length(float2(x,y*1.95))<0.39));
        float alpha = saturate(max(body,max(col.r,max(col.g,col.b))));
        return float4(saturate(col),alpha);
    }

    fragment float4 orbFragment(Raster in [[stage_in]], constant Params& u [[buffer(0)]],
                                constant float4* drops [[buffer(1)]]) {
        float2 world = (in.n.xy-u.viewport.xy)*u.viewport.zw;
        if (u.scene.x == 7) return tesla(world,u);
        if (u.scene.x == 4) return lava(world,u,drops);
        if (u.scene.x == 5) return float4(nacre(in,u),1);
        if (u.scene.x == 6) return cutGlass(in,u);
        if (u.scene.x == 1) return float4(chrome(normalize(in.n),in.depth,u),1);
        float size = 0.775+0.126*u.levels.x+0.045*u.levels.y;
        float2 xy = in.n.xy/size;
        float r = length(xy);
        float3 p = float3(xy,sqrt(saturate(1.0-dot(xy,xy))));
        float edge = 1-smoothstep(1-u.scene.z,1+u.scene.z,r);
        float3 color = float3(0.025,0.018,0.055);
        if (u.scene.x == 2) {
            color += wire(p,u) + 0.18*wire(float3(p.xy,-p.z),u);
        } else if (r < 1.0) {
            color += streamer(p,u);
            float shine = pow(saturate(dot(p,normalize(float3(-0.5,0.62,0.73)))),56.0);
            color += shine*0.72 + 0.38*pow(1.0-p.z,3.0)*u.cool.rgb;
        }
        float3 glass = mix(u.cool.rgb,u.warm.rgb,0.5+0.5*xy.y);
        color += glass * exp(-abs(1.0-r)*125.0);
        float alpha = max(edge,exp(-abs(r-1.0)*25.0)*0.42);
        return float4(mix(glass,color,edge)*alpha,alpha);
    }
    """
