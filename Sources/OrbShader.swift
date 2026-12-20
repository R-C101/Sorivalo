// Built at runtime so a standalone swiftc release needs no Metal toolchain.
// The CPU passes uniforms and a 32-band spectrum in a single 192-byte block.
let orbShader = """
    #include <metal_stdlib>
    using namespace metal;

    struct Params { float4 scene, levels, warm, cool; float spectrum[32]; };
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

    float smoothUnion(float d, float b) {
        float k = max(0.15-abs(d-b),0.0);
        return min(d,b) - k*k/0.60;
    }
    float lavaDistance(float3 p, thread float4* blobs) {
        float d = length(p - blobs[0].xyz) - blobs[0].w;
        for (int i=1;i<6;i++) d = smoothUnion(d,length(p-blobs[i].xyz)-blobs[i].w);
        return d;
    }
    float3 lava(float3 surface, constant Params& u) {
        float4 blobs[6];
        float t = u.scene.y;
        blobs[0] = float4(0.12*sin(0.75*t),0.05,0.07,0.365+0.13*u.levels.y);
        for (int i=1;i<6;i++) {
            float a = float(i)*2.39996+0.46*t;
            float b = sin(t*0.77+float(i)*3.4);
            blobs[i] = float4(0.43*cos(a),0.60*b,0.33*sin(a),0.16+0.055*sin(a*3.2)+u.levels.x*0.06);
        }
        float3 p = surface;
        float3 ray = refract(float3(0,0,-1),surface,0.87);
        float glow = 0;
        for (int i=0;i<32;i++) {
            float d = lavaDistance(p,blobs);
            glow = max(glow,0.09/(0.09+max(0.0,d)));
            if (d < 0.0025) {
                float2 ep = float2(0.003,0);
                float3 n = normalize(float3(lavaDistance(p+ep.xyy,blobs)-d,
                    lavaDistance(p+ep.yxy,blobs)-d,lavaDistance(p+ep.yyx,blobs)-d));
                float diffuse = saturate(0.5+dot(n,float3(-0.26,0.32,0.3)));
                float spec = pow(saturate(dot(n,normalize(float3(-0.4,0.48,1)))),35.0);
                float3 dye = mix(u.cool.rgb,u.warm.rgb,saturate(0.55+0.52*p.y+0.2*n.y));
                return dye*(0.32+0.88*diffuse)+spec*0.8+u.warm.rgb*pow(1-saturate(n.z),3.0)*0.46;
            }
            p += ray*d;
            if (dot(p,p)>1.01) break;
        }
        return glow*mix(u.warm.rgb,u.cool.rgb,0.55)*0.36;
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
        float sectors = 9.0;
        float angle = (atan2(p.y,p.x)+t*0.13)*sectors/(2*pi);
        float arm = floor(angle+0.5);
        float seed = 17.0*(arm-sectors*floor(arm/sectors));
        float unit = (2*pi/sectors)*r;
        float sy = sin(arm*2*pi/sectors-t*0.13);
        float origin = 0.30*rsqrt(1+4*sy*sy);
        float v = saturate((r-origin)/(0.88-origin));
        float channel = v+0.024*sin(t*5+seed);
        float rough = arcNoise(5*channel+seed+0.68*t)*0.16;
        rough += arcNoise(14*channel+seed*3-t)*0.088;
        rough += arcNoise(35*channel+seed*5+t*2)*0.051;
        rough += arcNoise(86*channel+seed*9-t*5)*(0.015+0.018*high);
        float dx = fract(angle+0.5)-0.5;
        float d = abs(dx-rough)*unit;
        float live = 0.5 + 0.5*arcNoise(seed*1.4+t*3.3);
        float energy = saturate(0.18+0.46*beat+0.4*high+0.61*live);
        float gate = smoothstep(origin,origin+0.05,r)*(1-smoothstep(0.86,0.9,r));
        float pixel = max(0.0015,u.scene.z*1.05);
        float core = spark(d,0.0022+beat*0.0035,pixel);
        float halo = 0.50*exp(-d*94)+0.24*exp(-d*20);
        for (int i=0;i<2;i++) {
            float branch = i==0 ? 0.21 : 0.55;
            float f = (v-branch)*3;
            float fork = (i==0 ? 1.0 : -1.0)*saturate(f)*(0.23+0.13*arcNoise(seed+channel*17+t));
            float dist = abs(dx-rough-fork)*unit;
            float fade = smoothstep(0.0,0.07,f)*(1-smoothstep(0.22,1.0,f));
            core += spark(dist,0.0015,pixel)*fade*0.66;
            halo += 0.39*exp(-dist*94)*fade;
        }
        float contact = length(float2(d,r-0.865));
        float3 tint = mix(u.cool.rgb,u.warm.rgb,v);
        float3 path = mix(tint,float3(1),0.82)*core*1.6+tint*halo;
        return (path*gate+u.warm.rgb*exp(-contact*40)) * (energy*energy+0.13);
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

    float3 tesla(float2 xy, constant Params& u) {
        float2 p = xy-float2(0,0.06);
        float rad = length(p);
        float3 col = 0.12*u.cool.rgb*exp(-rad*2.6);
        if (rad>0.11 && rad<0.97) col += discharge(p,u);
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
        float rim = abs(rad-0.893);
        col += u.warm.rgb*(0.27*exp(-rim*45)+0.54*exp(-rim*296));
        return col;
    }

    fragment float4 orbFragment(Raster in [[stage_in]], constant Params& u [[buffer(0)]]) {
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
            if (u.scene.x == 7) color += tesla(xy,u);
            else color += u.scene.x == 3 ? streamer(p,u) : lava(p,u);
            float shine = pow(saturate(dot(p,normalize(float3(-0.5,0.62,0.73)))),56.0);
            color += shine*0.72 + 0.38*pow(1.0-p.z,3.0)*u.cool.rgb;
        }
        float3 glass = mix(u.cool.rgb,u.warm.rgb,0.5+0.5*xy.y);
        color += glass * exp(-abs(1.0-r)*125.0);
        float alpha = max(edge,exp(-abs(r-1.0)*25.0)*0.42);
        return float4(mix(glass,color,edge)*alpha,alpha);
    }
    """
