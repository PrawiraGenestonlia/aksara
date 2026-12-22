#include <metal_stdlib>
using namespace metal;

// Camera rays and lighting are evaluated in the short-axis coordinate system.
// All reflected, transmitted and emitted type comes from the current Metal frame.
namespace Room {
// Mirror the five-vector World buffer assembled in KineticType.draw.
struct Scene {
    float4 screen;            // normalized width, height, pixel density, intensity
    float4 clock;             // playback seconds, LyricWorld id, seed, section light
    float4 dye, light;        // paired print colours
    float4 cue;               // pulse, light texture ready, controls, chapter
                              // 0 still, 1 rest, 2 verse, 3 statement, 4 reprise
};
struct Frame {float4 position [[position]]; float2 uv;};
constexpr sampler sampleInk(filter::linear,address::clamp_to_zero);
static float rand2(float2 a){
    float3 p=fract(float3(a.xyx)*float3(.1031,.103,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}
static float noise(float2 p){
    float2 i=floor(p),q=fract(p);
    q=q*q*(3.-2.*q);
    return mix(mix(rand2(i),rand2(i+float2(1,0)),q.x),
        mix(rand2(i+float2(0,1)),rand2(i+1.),q.x),q.y);
}
static float cloud(float2 p){
    float f=0.,a=.52;
    for(int i=0;i<4;++i){
        f+=a*noise(p);
        p=float2(p.x*1.73-p.y*1.04,p.x*1.04+p.y*1.73)+13.5;
        a*=.5;
    }
    return f;
}
static float2 rot(float2 a,float t){return float2(a.x*cos(t)-a.y*sin(t),a.x*sin(t)+a.y*cos(t));}
static float disk(float2 p,float r){return 1.-smoothstep(r-.001,r+.001,length(p));}
static float box(float2 p,float2 h){return 1.-smoothstep(-.001,.001,max(abs(p.x)-h.x,abs(p.y)-h.y));}
static float rod(float2 p,float2 a,float2 b,float w){
    float2 q=p-a,d=b-a;
    return disk(q-d*saturate(dot(q,d)/max(.000001,dot(d,d))),w);
}
static float glow(float2 p,float width){return width*width/(dot(p,p)+width*width);}
static float stars(float2 p,float t,float density){
    p*=density;
    float a=rand2(floor(p));
    float2 v=fract(p)-.16-.68*float2(fract(a*27.),fract(a*71.));
    return smoothstep(.78,1.,a)*(.55+.39*cos(t*1.2+198.*a))*exp(-dot(v,v)*110.);
}

// One pinhole camera for direct and reflected rays. The plane basis can
// rotate and pitch independently. Return local coordinates on the sheet at
// the ray intersection, with the third component storing forward distance.
static float3 planeHit(float2 screen,float2 sensor,float2 scale,float yaw,float tilt,float zoom) {
    float3 cameraRay=float3(screen*sensor,1.);
    float3 right=float3(cos(yaw),0.,-sin(yaw));
    float3 down=float3(sin(yaw)*sin(tilt),cos(tilt),cos(yaw)*sin(tilt));
    float3 normal=cross(right,down);
    float z=normal.z*zoom/max(.35,dot(normal,cameraRay));
    float3 point=z*cameraRay-float3(0,0,zoom);
    return float3(float2(dot(point,right),dot(point,down))/sensor/scale,z);
}

// Normalized centre x, centre y, uniform scale. Each row corresponds to a
// six-location group in LyricWorld.names. Keep this table in the constant
// address space to avoid a large dynamic array per fragment.
constant float3 location[] = {
    // Coasts
    {.56,.365,.853}, {.47,.324,.799}, {.393,.388,.719}, {.401,.368,.736}, {.586,.338,.769}, {.50,.349,.888},
    // Streets
    {.50,.403,.711}, {.478,.442,.808}, {.50,.409,.736}, {.457,.436,.763}, {.50,.525,.830}, {.548,.401,.705},
    // Gardens
    {.447,.453,.812}, {.419,.432,.775}, {.503,.439,.802}, {.486,.387,.817}, {.575,.436,.767}, {.495,.378,.825},
    // Live
    {.50,.405,.721}, {.457,.421,.702}, {.50,.455,.811}, {.451,.489,.785}, {.50,.421,.850}, {.51,.383,.68},
    // Orbit
    {.416,.388,.745}, {.412,.501,.756}, {.493,.541,.834}, {.50,.502,.846}, {.503,.376,.795}, {.561,.395,.824},
    // Desert
    {.415,.396,.755}, {.588,.341,.70}, {.389,.369,.685}, {.548,.306,.820}, {.534,.42,.718}, {.501,.378,.724},
    // Alpine
    {.45,.387,.83}, {.519,.539,.674}, {.523,.311,.79}, {.425,.352,.765}, {.56,.342,.797}, {.498,.338,.763},
    // Deep sea
    {.481,.374,.83}, {.562,.542,.829}, {.467,.539,.789}, {.53,.488,.811}, {.50,.455,.751}, {.421,.526,.777},
    // Windows
    {.50,.471,.764}, {.589,.407,.712}, {.50,.438,.797}, {.50,.446,.694}, {.434,.512,.734}, {.407,.407,.703},
    // Sky
    {.405,.321,.708}, {.518,.485,.811}, {.446,.444,.762}, {.58,.366,.747}, {.519,.318,.847}, {.558,.48,.792}
};

// The writing and its reflection share one camera. Horizontal and vertical
// scale are equal, including on a narrow phone. Pitch and roll are in radians.
struct Mount {
    float2 centre;
    float scale, yaw, pitch, roll;
};
static Mount mount(int id,float t,float seed,float portrait,float energy) {
    float3 loc=location[clamp(id,0,59)];
    float2 centre=mix(loc.xy,float2(.5,clamp(loc.y+.042,.405,.493)),portrait);
    float size=mix(loc.z,.901,portrait);
    float rock=t*.17+seed;
    float yaw=.044*sin(rock), pitch=.044*cos(rock*.66), roll=0.;
    float breath=.011*sin(t*.21+seed)+.015*energy;
    if(id==6 || id==8 || id==11 || id==18 || id==19 || id==23) {
        yaw=(.20+.033*sin(rock))*(id%2==0?1.:-1.);
        pitch=.096;
    }
    if(id<12 && id!=7 && id!=9) {
        centre.y=mix(centre.y,.379,portrait);
        size=mix(size,.803,portrait);
    }
    if(id==2) centre.y-=.011*portrait;
    if(id==4) {
        centre.y=mix(centre.y,.357,portrait);
        centre.x+=.021*sin(t*.15+seed)*(1.-portrait);
        yaw=-.13+.039*cos(.176*t);
        roll=.024*sin(.297*t+seed);
    }
    if(id==17 || id==38) {
        centre.y=mix(centre.y,.361,portrait);
        size=mix(size,.789,portrait);
    }
    if(id==25 || id==26 || id==55) {
        centre.y=mix(centre.y,.502,portrait);
        size=mix(size,.799,portrait);
    }
    if(id==54) {
        centre.y=mix(centre.y,.414,portrait);
        size=mix(size,.765,portrait);
        roll=-.014+.011*cos(rock);
    }
    if(id==58) {
        centre.y=mix(centre.y,.371,portrait);
        size=mix(size,.78,portrait);
    }
    if(id>=30 && id<=34) {
        centre.y=mix(centre.y,.354,portrait);
        size=mix(size,.789,portrait);
    }
    if(id==7) {yaw=-.127;pitch=-.028;roll=.009*sin(t*.8);}
    if(id==9) {
        yaw=.048+.014*cos(rock);pitch=.015;
        centre.x+=.009*sin(rock)*(1.-portrait);
        size=mix(size,.812,portrait);
        centre.y-=.026*portrait;
    }
    if(id==20) {
        centre=mix(float2(.429,.336),float2(.5,.362),portrait);
        size=mix(.748,.763,portrait);
        yaw=.047+.014*sin(.107*t);
        pitch=-.019;
    }
    if(id==35) {yaw=-.075;pitch=.032;}
    if(id==37) {
        // Track the gondola, keeping its hanger against the same cable.
        float journey=.033*sin(.135*t+seed);
        centre.x+=journey*(1.-portrait*.72);
        centre.y-=journey*.38;
        size=mix(size,.71,portrait);
        centre.y+=.069*portrait;
        yaw=.064;pitch=.038;
        roll=.012*sin(.63*t+seed)-.023;
    }
    if(id==39) {
        centre.y=mix(centre.y,.387,portrait);
        size=mix(size,.834,portrait);
        roll=.026*sin(.116*t+seed);
    }
    if(id==45) {centre.y+=.014*sin(t*.27);roll=.026*sin(rock);}
    if(id==52) {yaw=.068;pitch=.022;}
    return Mount{centre,size*(1.+breath),yaw*(1.-.5*portrait),pitch,roll};
}
static float2 sheet(float2 uv,Mount m,float aspect) {
    // Constrain the field of view even on an ultrawide display.
    float2 sensor=float2(clamp(aspect,.8,2.1),1.);
    float2 ray=rot((uv-m.centre)*sensor,m.roll)/sensor;
    return planeHit(ray,sensor,float2(m.scale),m.yaw,m.pitch,1.).xy;
}
static float soft(float d,float feather=.00135) {
    return 1.-smoothstep(-feather,feather,d);
}
static float rounded(float2 q,float2 halfSize,float radius) {
    float2 b=abs(q)-halfSize+radius;
    return length(max(b,0.))+min(max(b.x,b.y),0.)-radius;
}
static float glint(float d,float width) {return exp(-abs(d)/width);}
static float strain(float phase) {return .5+.5*cos(phase);}
static float distanceToLine(float2 p,float2 a,float2 b) {
    float2 v=b-a, q=p-a;
    return length(q-v*saturate(dot(q,v)/max(.000001,dot(v,v))));
}
// Soft-toed film response. Reserve the brightest values for the letters.
static float3 printLight(float3 color) {
    color=max(color,0.);
    float high=max(color.r,max(color.g,color.b));
    return color*(1.04-.43*smoothstep(.38,1.74,high))/(1.+.23*max(0.,high-1.35));
}

// Layered waterfront. Neighbouring rooms share a circuit, so towers read
// as pieces of a city from the sofa rather than a field of single pixels.
static float3 buildings(float2 p,float t,float key,bool ruin,float3 c) {
    for(int j=0;j<3;++j) {
        float k=float(j);
        float u=(p.x+t*(.001+.0019*k))*(8.3+1.3*k)+key+31.*k;
        float block=floor(u), r=rand2(float2(block,73.+key));
        float h=(.067+.254*r*r+.053*abs(p.x))*(1.08-.267*k);
        float x=fract(u);
        float crown=step(.54,r)*(.057*soft(abs(x-.53)-.267,.006)+.014*soft(abs(x-.53)-.43,.006));
        float y=p.y+h+crown;
        if(ruin) y-=.031*noise(float2(u*18.,p.y*71.));
        float2 antenna=float2((x-.53)*.119,y+.036);
        if(y<0.) {
            if(crown>.06 && r>.71) {
                c+=float3(.061,.082,.111)*soft(abs(antenna.x)-.0015)*step(.0,antenna.y);
                c+=float3(.92,.19,.033)*glow(antenna,.0036)*(.26+.53*strain(t*2.+r*32.));
            }
            continue;
        }
        float2 grid=float2(x*(5.+floor(3.*r)),(p.y+h)*57.);
        float suite=rand2(float2(block,floor(grid.y)+key));
        float address=rand2(floor(grid)+float2(block,k));
        float group=smoothstep(.33,.78,suite*.57+address*.43);
        float2 window=abs(fract(grid)-.5)-float2(.251,.166);
        float bulb=soft(max(window.x,window.y),.095)*group;
        float3 lamp=mix(float3(.169,.477,.738),float3(.949,.587,.273),step(.39,fract(suite*39.)));
        float3 fog=float3(.073,.128,.193);
        float3 tower=float3(.016,.032,.049)+fog*(1.-.39*k)+.013*r;
        tower+=.032*soft(x-.166,.006)+.031*glint(x-.977,.014);
        tower+=bulb*lamp*(ruin?.22:.563)*smoothstep(.02,.105,y);
        tower+=lamp*.166*step(.82,r)*glint(y-.019,.004);
        if(ruin) tower+=float3(.94,.163,.038)*glow(float2(x*.084,y-.02),.016)*(.46+.36*sin(t*3.+r*9.));
        c=tower;
    }
    return c;
}

static float3 peaks(float2 p,float3 sky,float3 rock,float key,float amount,bool snow){
    float3 c=sky;
    for(int i=0;i<3;++i){
        float k=float(i);
        float2 q=float2(p.x*(3.+k)+k*17.+key,12.5+key);
        float ridge=cloud(q*1.5);
        float d=p.y+(.085+.34*ridge+.077*abs(p.x)-.079*k)*amount;
        if(d>0.){
            float shade=cloud(q*3.-float2(p.y*13.,p.y*5.));
            float3 stone=rock*(.4+shade*.8);
            if(snow)stone+=float3(.72,.78,.89)*smoothstep(.34,.6,shade-d*3.);
            c=mix(stone,sky,.48-.18*k);
        }
    }
    return c;
}

static float forest(float2 p,float t,float width,float key) {
    float u=p.x/width+t;
    float r=rand2(float2(floor(u),key));
    float high=1.31+1.57*r;
    float y=-p.y/(high*width);
    float x=fract(u)-.5;
    float wind=.029*sin(7.*y+26.*r);
    float terminal=max(0.,1.-y);
    float layer=fract(y*(8.+floor(6.*r))+.26*abs(x));
    float branches=terminal*(.223+.226*layer+.047*strain(y*123.+r))+.009;
    float crown=soft(abs(x+wind)-branches,.018)*soft(y-1.,.013);
    return crown*soft(-y,.007);
}

// Stagger the crowd in depth. A few people raise one arm, some hold a
// phone, and others just listen. Adjacent hands never move in lockstep.
static float people(float2 p,float t,float key,bool zombies) {
    float mask=0.;
    for(int row=0;row<2;++row) {
        float k=float(row);
        float scale=1.+.42*k;
        float pos=p.x*14./scale+.118+k*.481;
        float r=rand2(float2(floor(pos),14.+k+key));
        float gesture=fract(r*139.63);
        float x=(fract(pos)-.5)*.0714;
        float wave=t*(zombies?.48:1.36)+r*18.;
        float2 q=float2(x,(p.y+.041-.097*k)/scale+.056*r+.026*gesture+.005*sin(wave));
        q.x+=.006*sin(wave*.79)*smoothstep(.0,.108,-q.y);
        float side=fract(r*64.1)>.48?-1.:1.;
        float skull=length((q+float2(0,.059))*float2(1.,.819))-.012-.005*fract(41.*r);
        float shoulder=length((q+float2(0,.004))*float2(1.113+.154*gesture,1.))-.039;
        if(gesture>.62) skull=min(skull,abs(q.x)-.015+max(0.,abs(q.y+.052)-.009));
        if(gesture<.19) skull=min(skull,length(q+float2(.009,.075))-.008);
        float body=soft(min(skull,shoulder),.002)+rod(q,float2(0,-.03),float2(0,-.052),.009);
        if(gesture>.623 || zombies) {
            float2 upper=float2(.018*side,-.026);
            float2 elbow=float2(.029*side,-.069+.009*cos(wave));
            float2 wrist=float2(.017*side+.012*sin(wave),-.102-.018*sin(wave*.62));
            float arm=rod(q,upper,elbow,.0056)+rod(q,elbow,wrist,.0046);
            arm+=disk((q-wrist)*float2(1.,.71),.006);
            if(gesture>.929) arm+=box(q-wrist+float2(0,.009),float2(.010,.006));
            if(zombies) arm+=rod(q,wrist,wrist+float2(.004,-.014),.002);
            body+=arm;
        }
        mask=max(mask,saturate(body+step(.0,q.y))*(.674+.326*k));
    }
    return mask;
}

static float3 atmosphere(float2 p,float3 night,float3 horizon,float t,float seed,float sunX,float sunY,float size,float horizontal){
    float2 ray=p-float2(sunX,sunY);
    ray.x*=horizontal;
    float sky=smoothstep(-.65,.07,p.y);
    float3 c=mix(night,horizon,sky*sky);
    float haze=cloud(p*float2(3.,11.)+float2(seed+t*.014,seed));
    c+=horizon*.21*smoothstep(.33,.79,haze)*sky;
    c*=.83+.33*haze;
    c+=float3(1.,.84,.66)*(disk(ray,size)*.83+glow(ray,size*2.1)*.5)*(1.-.42*smoothstep(.49,.68,haze));
    c+=stars(p, t,86.)*(1.-sky)*.56;
    return c;
}
// Near-plane scene masks and fine details use perspective-correct distances.

// Rain is fixed to the passenger's pane. Headlamps, lit rooms and overhead
// lines travel past at three different speeds on the far side of the glass.
static float3 rainGlass(float2 p,float t,float3 light) {
    float3 spill=0.;
    for(int i=0;i<2;++i) {
        float scale=1.+1.34*i;
        float2 grid=p*float2(41.,26.)*scale;
        float column=rand2(float2(floor(grid.x),53.));
        grid.y+=column*5.-t*(.12+.42*column)*(i==0?1.:.23);
        float r=rand2(floor(grid));
        float2 d=fract(grid)-.5;
        d.x+=.602*(fract(7.6*r)-.5);
        d.y+=.521*(fract(164.*r)-.5);
        float radius=.021+.136*r*r;
        d.y*=1.19;
        float ridge=glint(length(d)-radius,.021);
        float streak=glint(d.x,.026)*step(d.y,0.)*smoothstep(-.244,.0,d.y);
        float spec=glow(d-float2(-.3,.64)*radius,.039);
        spill+=(.14*light*ridge+.48*spec+.116*streak*light)*step(.35,r)/scale;
    }
    return spill;
}
static float3 bokeh(float2 uv,float key,float3 cold,float3 amber) {
    float r=rand2(floor(uv)+key);
    float2 offset=float2(fract(62.*r),fract(317.*r))-.5;
    float2 p=fract(uv)-.5+.51*offset;
    float radius=.037+.152*r*r;
    float ring=soft(length(p)-radius,.032)+.36*glint(length(p)-radius,.017);
    float3 lamp=mix(cold,amber,step(.42,fract(12.91*r)));
    return lamp*smoothstep(.38,.86,r)*(.61*ring+.17*glow(p,.125))*soft(length(p)-.209,.025);
}
static float3 lastTram(float2 sky,float2 pane,float3 dye,float t,float seed,float pulse,float light) {
    float3 cold=mix(float3(.048,.562,.629),dye,.26);
    float3 amber=float3(.988,.492,.168);
    float3 black=float3(.009,.019,.034);
    float3 c=black+cold*.19*glow(sky-float2(.41,-.19),.431);
    float height=sky.y+.063;
    c+=amber*.21*glow(float2(sky.x+.421,height),.263);
    c+=bokeh((sky+float2(.033*t,0.))*14.7,seed,cold,amber)*.38;
    float2 pole=float2((fract(sky.x*1.41+t*.143)-.5)*.72,sky.y+.409);
    float span=pole.y+.384*pole.x*pole.x;
    float wire=soft(abs(pole.x)-.006)+soft(abs(span)-.0015)+soft(abs(span-.039)-.001);
    c=mix(c,black*.58,saturate(wire));
    float2 lightPole=pole-float2(.064,.077);
    c=mix(c,black,rod(pole,float2(0,.009),float2(.064,.077),.0036));
    c+=amber*(.67*glow(lightPole,.029)+.29*glow(lightPole,.113));
    // The last car of the opposing line is visible through the lower glass.
    float2 car=float2((fract(sky.x*.426-.048*t+seed*.65)-.5)*2.34,height+.021);
    float rail=rounded(car,float2(.826,.095),.029);
    if(rail<.121) {
        float x=abs(car.x);
        float3 body=mix(float3(.342,.074,.043),cold*.136,step(car.y,.025));
        float2 aperture=float2((fract((car.x+.022)*9.)-.5)/9.,car.y+.015);
        float mask=soft(rounded(aperture,float2(.045,.034),.008),.003)*soft(x-.77,.006);
        float r=rand2(float2(floor((car.x+.022)*9.),57.));
        float3 rim=mix(float3(1.,.703,.279),cold,.35*r);
        float2 head=(aperture-float2(.056*(r-.5),.012+.021*fract(r*7.21)))*float2(1.,.771);
        float commuters=soft(length(head)-.011,.003)*step(.36,r);
        body+=mask*rim*(.56+.23*r-.43*commuters);
        body+=.25*glint(car.y-.027,.004)+.13*glint(car.y+.073,.004);
        c=mix(c,body,soft(rail,.004));
        c+=amber*1.32*glow(float2(x-.786,car.y-.052),.018);
    }
    c+=.73*bokeh(float2(sky.x+.183*t,sky.y)*7.19,67.,cold,amber)*glint(height,.177);
    float2 rain=pane*float2(1.68,1.);
    c+=rainGlass(rain,t,mix(amber,cold,smoothstep(-.21,.38,pane.x)))*.66;
    float scatter=noise(rain*8.+seed);
    float outer=smoothstep(.124,.538,length(pane*float2(1.,1.29)));
    c*=.39+.71*outer;
    c+=cold*(.092+.16*outer)*scatter;
    c+=amber*.089*glint(pane.x+.3*pane.y+.28,.063);
    c+=cold*(.08+.11*light+.08*pulse)*glint(pane.x+.27*pane.y-.394,.139);
    return c;
}
static float3 tramFrame(float2 p,float3 c,float3 hue,float t,float portrait) {
    float3 brass=float3(.687,.442,.216);
    float3 rubber=float3(.012,.016,.019);
    float2 v=p-float2(0.,.012);
    float x=abs(v.x);
    float edge=rounded(v,float2(.512,.413),.078);
    float blaze=strain(v.x*23.+t*.339)*.33+strain(v.x*5.-t*.6)*.61;
    float3 enamel=mix(float3(.091,.025,.021),float3(.113,.053,.034),strain(v.y*44.));
    enamel+=brass*blaze*.13;
    c=mix(c,enamel,soft(-edge));
    c=mix(c,rubber,soft(abs(edge-.009)-.011));
    c+=brass*blaze*(glint(edge-.024,.005)+.48*glint(edge-.033,.002)+.72*glint(edge+.009,.002));
    c+=hue*glint(edge+.036,.024)*.114;
    float rail=abs(p.y+.481);
    c=mix(c,rubber+brass*.19*blaze,soft(rail-.013));
    c+=.53*brass*glint(p.y+.486,.003);
    // Short hanging leather handles with a polished ring grip.
    float2 handle=p-float2(sign(p.x)*.398,-.481);
    handle=rot(handle,.032*sin(t*1.19+p.x));
    handle.y*=1.+.17*portrait;
    float strap=soft(abs(handle.x)-.007)*soft(abs(handle.y-.043)-.052);
    float grip=abs(length((handle-float2(0,.128))*float2(mix(1.62,.52,portrait),1.))-.041);
    c=mix(c,rubber,soft(grip-.008));
    c=mix(c,enamel,strap);
    c+=brass*(.54*glint(grip,.003)+.7*disk(handle-float2(0,.074),.0047));
    float cushion=rounded(float2(x-.475,p.y-.714),float2(.229,.213),.074);
    c=mix(c,rubber+float3(.134,.035,.017)*glint(cushion+.018,.094),soft(cushion));
    c+=brass*.13*glint(cushion+.014,.003);
    return c;
}

static float3 coast(float2 p,float3 c,int id,float t,float seed,float portrait) {
    float3 dark=float3(.017,.036,.059);
    float3 gold=float3(.997,.719,.349);
    if(id==1) {
        c=buildings(p,t,seed,false,c);
        float2 mast=p-float2(-.536+.203*portrait,-.029);
        mast.y+=.004*sin(t*.73);
        float x=abs(mast.x);
        float hull=soft(rounded(mast-float2(0,.021),float2(.096,.013),.011));
        float sail=step(-.171,mast.y)*step(mast.y,0.)*soft(x-.078-.431*mast.y);
        c=mix(c,dark*.49,hull);
        c=mix(c,float3(.221,.296,.331),sail);
        c*=1.-.66*soft(x-.002)*step(-.181,mast.y);
        c+=gold*glow(mast+float2(0,.177),.006);
    } else if(id==3) {
        float2 q=p-float2(.571-.227*portrait,0);
        float x=abs(q.x);
        float side=.057+.096*q.y;
        float tower=soft(x-side)*soft(-q.y-.282);
        float3 paint=mix(float3(.321,.086,.057),float3(.66,.659,.592),step(.51,fract(q.y*14.)));
        c=mix(c,paint*(.16+.537*glint(q.x+.018,.024)),tower);
        float rail=soft(rounded(q+float2(0,.281),float2(.056,.017),.007));
        float lantern=soft(rounded(q+float2(0,.317),float2(.026,.029),.008));
        c=mix(c,dark,saturate(rail+lantern));
        float2 v=q+float2(0,.321);
        float y=v.y+v.x*(.138*sin(t*.43));
        float width=.006+.046*abs(v.x);
        float beam=step(v.x,0.)*glint(y,width)*exp(-abs(v.x)*1.28);
        c+=gold*(glow(v,.027)*1.32+.431*beam);
        float cliff=q.y+.097-abs(q.x)*.329+.027*noise(q*64.);
        c=mix(c,dark,soft(-cliff));
    } else {
        for(int i=0;i<3;i++) {
            float z=float(i);
            float freq=id==5?6.13:3.73;
            float ridge=noise(float2(p.x*freq+z*31.,seed));
            float summit=.191*ridge+.032*noise(float2(p.x*43.,seed));
            summit*=smoothstep(.032,.579,abs(p.x+.109*z));
            if(id==5) summit+=.078*sin((p.x+.277*z)*11.);
            float h=p.y+summit-.061*z;
            c=mix(c,mix(dark,c,.411-.172*z),soft(-h));
        }
    }
    return c;
}

static float3 street(float2 p,float3 c,int id,float t,float key,float3 neon) {
    bool distress=id==8;
    c=buildings(p,t*.65,key,distress,c);
    float u=abs(p.x);
    if(id==10) {
        float2 d=float2(p.x,p.y*.91);
        float r=length(d);
        float a=fract(.26/max(.018,r)+t*.31);
        float edge=smoothstep(.1,.52,r);
        float angle=atan2(d.x,d.y);
        float groove=glint(fract(angle*4.456)-.5,.054);
        float tube=glint(a-.87,.062)*edge;
        c=mix(float3(.014,.032,.064),neon,(tube*.52+.104*groove)*edge);
        c+=.38*neon*glow(d,.145)+.084*groove*edge;
        c+=float3(.14,.747,.891)*glint(abs(angle)-1.71,.02)*edge;
        return c;
    }
    if(id==11) {
        float2 q=p-float2(-.493,0);
        float tower=soft(abs(q.x)-.023+.035*q.y)*soft(-q.y-.387);
        float cap=soft(rounded(q+float2(0,.386),float2(.092,.032),.014));
        c=mix(c,float3(.017,.025,.039),saturate(tower+cap));
        c+=float3(1.,.15,.04)*glow(q+float2(0,.441),.009)*(.55+.45*sin(t*2.));
        c+=neon*.41*cap*glint(q.y+.392,.008);
        c+=.39*float3(.376,.681,.972)*glow(float2(fract(p.x*13.)-.5,p.y*13.+.16),.105);
        return c;
    }
    float z=.275/max(.005,u);
    float2 wall=float2(z-.016*t,p.y*z);
    float face=step(-.31-.46*noise(float2(floor(wall.x*2.),key)),wall.y)*smoothstep(.194,.484,u);
    float2 tiles=wall*float2(14.,32.);
    float light=rand2(floor(tiles)+key);
    float window=soft(rounded(fract(tiles)-.5,float2(.29,.27),.057),.034);
    float3 accent=distress?float3(1.,.18,.04):neon;
    float3 tint=mix(accent,float3(1.,.52,.21),step(.67,light));
    float3 facade=float3(.031,.039,.071)+light*window*step(.61,light)*tint*.35;
    float stripe=fract(wall.x*4.+key*.31);
    float level=glint(wall.y+.068,.027);
    facade+=accent*glint(stripe-.912,.055)*step(-.33,wall.y)*.284;
    facade+=accent.zyx*level*(.117+.172*light);
    c=mix(c,facade,face);
    for(int i=0;i<3;i++) {
        float d=float(i)+1.;
        float2 lamp=float2(u-.629/d,p.y+.413/d);
        c*=1.-.92*rod(lamp,float2(0,0),float2(0,.51/d),.005/d);
        c+=float3(1.,.47,.14)*(glow(lamp,.035/d)+.69*disk(lamp,.01/d));
    }
    return c;
}

static float3 cherry(float2 p,float3 c,float t,float3 ink) {
    float u=p.x;
    float y=p.y+.672-.48*u+.019*sin(8.*u);
    float bend=.14*sin(.36*t+u*3.);
    float cell=u*5.-.132;
    float i=floor(cell);
    float v=rand2(float2(i,81.));
    float x=(fract(cell)-.5)*.2;
    float branch=soft(abs(y)-max(0.,u*.032))*smoothstep(.046,.23,u);
    float2 twig=float2(.064-.13*v+.034*bend,-.089-.076*v);
    float stem=distanceToLine(float2(x,y),float2(0,0),twig);
    float2 d=float2(x,y)-twig;
    float blossom=0.;
    float3 petals=0.;
    for(int n=0;n<3;n++) {
        float which=float(n);
        float2 b=d-.037*float2(sin(4.1*which+v),cos(3.21*which+v));
        float angle=atan2(b.y,b.x)+which+.3*t*.19;
        float r=length(b);
        float width=.018+.009*v;
        float petal=soft(r-width*(.77+.216*sin(angle*5.)));
        float3 color=mix(float3(.957,.237,.362),float3(.997,.796,.767),saturate(r/width));
        color+=float3(.326,.461,.147)*glint(r,.004);
        petals=mix(petals,color,petal);
        blossom=max(blossom,petal);
    }
    float coverage=smoothstep(.061,.22,u);
    c=mix(c,ink,saturate(branch+soft(stem-.004)*coverage));
    return mix(c,petals,coverage*blossom*.87);
}
static float3 garden(float2 p,float2 q,float3 c,int id,float t,float seed) {
    float3 shade=float3(.005,.04,.038);
    float3 tint=id==13?float3(.94,.29,.48):float3(.29,.75,.32);
    float sun=atan2(p.x-.38,p.y+.862);
    c+=.211*tint*noise(float2(sun*35.+sin(t*.28),seed))*(1.-smoothstep(-.55,.29,p.y));
    float wall=cloud(p*5.+float2(seed,t*.021));
    float surround=smoothstep(.3,.73,length(p*float2(.87,1.35)+float2(0,.17)));
    c=mix(c,shade*(.44+1.3*wall),surround*smoothstep(.18,.57,wall));
    if(id==12 || id==16) {
        float2 d=p*float2(7.3,9.6)+float2(.071*t,seed);
        float r=rand2(floor(d));
        float2 b=fract(d)-.5+(r-.5)*.43;
        float3 bulb=mix(tint,float3(.977,.626,.178),r);
        c+=bulb*(.17+.08*strain(r*73.+t*.43))*soft(length(b)-.231,.095)*surround;
        // Curving blades of grass are backlit by the fireflies.
        float q=p.x*39.+.57*sin(p.y*6.+t*.44);
        float blade=fract(q);
        float h=.281*rand2(float2(floor(q),seed));
        float y=p.y-.298+h;
        float grass=soft(abs(blade-.5)-.039-.79*y,.026)*soft(-y);
        c=mix(c,shade*.52+tint*glint(blade-.51,.058)*.22,grass);
    }
    if(id==13) {
        c=cherry(p,c,t,float3(.043,.017,.032));
        float slope=p.y-.137-.068*sin(7.*p.x+seed);
        c=mix(c,float3(.127,.068,.136)+tint*.123*wall,soft(-slope,.032));
    }
    if(id==15) {
        for(int i=0;i<3;i++) {
            float z=float(i);
            float2 ground=float2(p.x,p.y-.051-.094*z+.071*sin(p.x*6.+z));
            float needles=forest(ground,(.012+.014*z)*t,.125+.063*z,seed+z);
            float shadeLine=max(needles,soft(-ground.y));
            c=mix(c,shade*(1.871-.71*z),shadeLine*smoothstep(.221,.449,abs(q.x))*min(1.,.52+.28*z));
        }
    }
    if(id==14) {
        for(int i=0;i<3;i++) {
            float x=p.x*(4.+float(i))+seed+.031*sin(t*.24+i);
            float r=rand2(float2(floor(x),3.));
            float u=fract(x+p.y*(.19-r*.29))-.5;
            float trunk=soft(abs(u)-.051-.054*r,.008)*smoothstep(.281,.461,abs(q.x));
            float node=glint(fract(p.y*4.7+r)-.5,.037);
            float3 shell=shade*float(i+1)+tint*(.28*glint(u+.021,.049)+.151*node);
            c=mix(c,shell,trunk);
        }
    }
    if(id==17 && p.y>0.) {
        float y=max(.024,p.y+.011);
        float2 world=float2(p.x,.29)/y*1.26;
        world.x+=.046*sin(t*.33+world.y*3.);
        float2 leafUV=fract(world)-.5;
        float r=rand2(floor(world));
        float radius=length(leafUV);
        float phi=atan2(leafUV.x,leafUV.y)+r*17.;
        float reach=.31+.048*r-.096*powr(strain(phi),21.);
        float pad=soft(radius-reach,.012)*step(.39,r);
        float veil=noise(float2(p.x*12.,p.y*176.+t*.43));
        float3 water=float3(.016,.103,.124)+veil*float3(.121,.202,.211);
        water+=tint*.164*glint(radius-.421,.012);
        float3 leaf=tint*(.21+.11*r+.078*strain(phi*11.)+.18*glint(radius-reach,.028));
        float3 lotus=float3(1.,.512,.55)*soft(radius-.116-.043*sin(8.*phi),.019)*step(.736,r);
        c=mix(water,leaf+lotus,pad);
    }
    return c;
}

static float3 concert(float2 p,float3 c,int id,float t,float3 neon,float pulse,float aspect) {
    if(id==23) {
        c=buildings(p,t,43.,true,c);
        c+=float3(.36,.044,.01)*cloud(p*6.-t*.076);
    }
    if(id==19) c=peaks(p,c,float3(.08,.021,.067),4.,.63,false);
    if(id==21) {
        float2 d=p*float2(aspect/max(.92,aspect),1.)-float2(min(.546,.311*aspect),-.603);
        d/=mix(.49,1.,smoothstep(.48,1.47,aspect));
        float r=length(d);
        float2 panel=float2(atan2(d.x,d.y)*9.+t*.46,asin(min(.999,r/.128))*9.);
        float3 sparkle=mix(neon,neon.zyx,rand2(floor(panel)+71.));
        float lit=rand2(floor(panel));
        c=mix(c,sparkle*(.117+.796*lit),disk(d,.128));
        c+=stars(rot(p,.092*t),t,24.)*neon*.76;
        c+=neon*(.33+.38*pulse)*glow(d,.178);
    }
    float haze=cloud(p*float2(2.7,5.1)+float2(.059*t,43.));
    for(int i=0;i<6;++i) {
        float k=float(i);
        float2 origin=float2((k-2.5)*.242,-.071);
        float2 d=p-origin;
        float angle=sin(t*.32+k*3.45)*.881;
        if(id==22) angle=.44*sin(t*.5+k)+.4*sign(origin.x);
        float beam=abs(d.x+angle*d.y);
        float3 rgb=mix(neon,neon.zyx,step(3.,k));
        float spread=id==22?.033:.126;
        float cone=exp(-beam/(abs(d.y)*spread+.005));
        c+=rgb*(cone*.46*step(d.y,0.)*(.24+haze)+glow(d,.023)*1.25)*(.59+.37*pulse);
    }
    if(id==22) {
        float perimeter=max(abs(p.x),abs(p.y+.32)*1.42);
        float tube=fract(perimeter*8.-t*.169);
        float3 laser=mix(float3(.15,1.,.81),float3(1.,.12,.66),smoothstep(-.32,.32,p.x));
        c+=laser*exp(-25.*abs(tube-.5))*smoothstep(.349,.597,perimeter);
    }
    if(id==18) {
        float x=abs(p.x)-.681;
        float speaker=soft(rounded(float2(x,p.y+.341),float2(.051,.231),.018));
        float cabinet=step(.94,fract(p.y*17.));
        c=mix(c,float3(.021,.026,.048)+.074*cabinet,speaker);
        c+=neon*glint(abs(x)-.066,.011)*soft(abs(p.y+.326)-.26)*(.42+.29*pulse);
        float2 truss=float2((fract(p.x*12.)-.5)/12.,p.y+.636);
        c+=neon*(.16*glint(truss.y,.009)+.347*glow(truss,.014));
    }
    return c;
}

static float3 celestial(float2 sky,float3 veil,int id,float t,float key,float3 neon,float aspect,float light) {
    float2 p=sky*float2(aspect/max(.92,aspect),1.);
    float field=min(1.,aspect*.67);
    float3 c=float3(.008,.011,.03)+.128*veil+stars(p,t,111.)*.81;
    float mist=cloud(rot(p,.85)*float2(2.,7.)+key+t*.006);
    float dust=cloud(rot(p,.81)*float2(7.,25.)+key+t*.004);
    float3 nebula=mix(float3(.229,.177,.552),neon,.37);
    c+=nebula*(.18+.27*dust)*smoothstep(.36,.81,mist);
    float2 q=p-float2(min(.613,.311*aspect)+.014*sin(t*.093),-.551+.029*field);
    float r=length(q);
    if(id==25 || id==24) {
        float radius=(id==25?.143:.091)*(.412+.588*field);
        float depth=sqrt(max(0.,radius*radius-r*r));
        float3 normal=float3(q.x,q.y,depth)/radius;
        float f=id==24 ? cloud(q*22.+key) : noise(float2(7.,(q.y+q.x*.33)*109.+.7*sin(t*.21)));
        float3 silver=mix(neon,float3(.476,.701,.971),.39);
        float3 surface=mix(float3(.24,.27,.43),silver,.28+f*.61);
        float incidence=max(.076,dot(normal,float3(-.74,-.46,.402)));
        float rim=glint(r-radius,.004)*incidence;
        c+=neon*glow(q,radius)*.183;
        c=mix(c,surface*(.115+.92*incidence),disk(q,radius));
        c+=silver*.53*rim;
        float2 orbit=rot(q,.34);
        float band=length(orbit*float2(1.,4.71))/radius;
        if(id==25 && (orbit.y>0. || r>radius)) {
            float rings=smoothstep(1.26,1.33,band)*soft(band-2.06,.078);
            rings*=1.-.92*glint(band-1.74,.037);
            c+=silver*rings*(.314+.167*sin(band*107.));
        }
    } else if(id==26) {
        float2 diskRay=p-float2(-.486*field,-.569+.054*field);
        float radius=length(diskRay);
        float angle=atan2(diskRay.y,diskRay.x);
        float arc=.128*(.372+.628*field);
        float3 flame=mix(float3(1.,.369,.102),neon,.138);
        float corona=.496+.613*noise(float2(angle*13.,key+t*.19));
        c+=flame*glint(radius-arc,.059)*corona;
        c=mix(c,float3(.011,.016,.028),disk(diskRay,arc));
        c+=float3(.964,.735,.431)*glint(radius-arc,.003);
        float2 spark=diskRay-arc*float2(cos(t*.123),sin(t*.123));
        c+=flame*(.636+.37*light)*glow(spark,.023);
    } else if(id==27) {
        for(int i=0;i<3;i++) {
            float x=p.x+.22*i;
            float ridge=.127*sin(x*4.+t*.173)+.069*sin(x*7.2-t*.228)-.341;
            float3 tint=mix(float3(.025,.89,.527),float3(.54,.24,.97),float(i)*.45);
            float curtain=exp(-abs(p.y-ridge)*(p.y<ridge?6.:52.));
            float band=noise(float2(x*81.+.14*t,t*.17));
            c+=tint*(.18+.44*band)*curtain;
        }
    } else if(id==29) {
        float2 a=rot(p,.49);
        float row=floor(a.y*12.);
        float x=fract(a.x*.54+t*.12+rand2(row));
        float delta=fract(a.y*12.)-.5;
        c+=step(x,.25)*neon*exp(-x*19.)*glint(delta,.022);
        c+=glow(float2(x*8.,delta),.048)*neon;
    }
    float edge=p.y+.063-.19*p.x*p.x;
    if(id==28 || id==24) {
        float3 air=float3(.261,.49,.991);
        c+=air*(.82*glint(edge,.031)+.29*glint(edge,.113));
        if(edge>0.) {
            float2 land=float2(p.x*6.+t*.035,edge*22.);
            float continent=cloud(land);
            float3 earth=mix(float3(.018,.036,.067),float3(.27,.43,.57),continent);
            earth+=float3(.986,.618,.257)*stars(land,t,26.)*step(.48,continent);
            c=earth*exp(-edge*5.7)+air*glint(edge,.011);
        }
    } else {
        float height=.067*noise(float2(p.x*9.,key))+.013*noise(float2(p.x*79.,key));
        c=mix(c,float3(.009,.018,.042),soft(-edge-height,.002));
    }
    return c;
}

static float3 monument(float2 q,float3 c,float3 gold,float light) {
    float2 slab=q+float2(.018,.0);
    float border=rounded(slab,float2(.492,.396),.01);
    float edge=rounded(q,float2(.464,.39),.008);
    float grain=noise(q*float2(171.,15.));
    float3 side=float3(.183,.072,.056)*(.613+.623*grain);
    c=mix(c,side,soft(border));
    float3 stone=float3(.038,.023,.071)+float3(.063,.044,.059)*grain;
    stone+=gold*glint(edge,.024)*(.241+.097*light);
    stone+=gold*glint(edge+.029,.002)*.372;
    float2 title=float2(abs(q.x)-.403,q.y);
    float inlay=abs(abs(title.x)+.14*abs(fract(title.y*11.)-.5)-.028);
    stone+=gold*glint(inlay,.002)*.204*step(.28,abs(q.y));
    c=mix(c,stone,soft(edge));
    return c+gold*glint(edge,.004)*.41;
}
static float3 desert(float2 p,float2 surface,float3 c,int id,float t,float key,float3 dye,float light) {
    float3 stone=float3(.163,.064,.043);
    float3 gold=mix(float3(.971,.438,.157),dye,.21);
    float3 dust=mix(float3(.877,.359,.112),dye,.23);
    // The valley is a long receding procession. At the mesa the near
    // wall rises to the right, leaving the opposite sky for the inscription.
    if(id==31 || id==32) {
        for(int i=0;i<4;i++) {
            float k=float(i);
            float x=id==31 ? -.546+k*.422 : -.738+k*.463;
            float2 q=p-float2(x,0.);
            float height=id==31 ? .338*exp(-.51*k) : .07+.027*k*k+.067*strain(k);
            float d=q.y+height;
            float grit=noise(71.*q);
            float face=abs(q.x)-.844*d+.003*grit;
            float strata=fract(q.y*(id==31?96.:39.));
            float shadow=smoothstep(.0,.005,q.x-.17*d);
            if(id==32) {
                face=abs(q.x)-(.05+.023*k)-.235*d-.029*noise(float2(q.x*17.,q.y*67.));
                face=max(face,.023*grit-d);
                shadow=.58+.26*strain(q.x*69.)+.21*strain(q.y*91.);
            }
            float3 masonry=mix(stone*.74,dust*.81,shadow);
            masonry*=.82+.18*grit-.117*glint(strata-.09,.079);
            c=mix(c,masonry,soft(face));
        }
    }
    if(id==33) {
        float index=floor(p.x*3.+.35);
        float r=rand2(float2(index,key));
        float distance=smoothstep(.17,.593,abs((index+.15)/3.));
        float radius=(.073+.072*r)*mix(.51,1.,distance);
        float height=mix(.077+.014*r,.139+.082*r,distance);
        float2 q=float2((fract(p.x*3.+.35)-.5)/3.,p.y+height);
        float tower=soft(abs(q.x)-.003-.013*q.y)*step(0.,q.y);
        float2 wing=rot(q,t*(.367+.14*r)+index);
        float fan=disk(q,.009);
        for(int i=0;i<3;i++) {
            fan+=soft(abs(wing.x+.042*wing.y)-.007+.037*wing.y)*soft(abs(wing.y-radius*.5)-radius*.5);
            wing=rot(wing,2.0944);
        }
        c=mix(c,float3(.153,.08,.097),saturate(tower+fan));
        c+=gold*glow(q,.008)*.48;
    }
    float broad=id==30?1.34:id==31?.48:id==32?.33:id==33?.55:id==34?.72:1.;
    if(id==33) { stone=float3(.054,.045,.124); dust=mix(float3(.492,.311,.405),dye,.21); }
    if(id==34) { stone=float3(.127,.068,.088); dust=float3(.773,.418,.263); }
    if(id==32) { stone=float3(.237,.036,.016); dust=float3(.822,.236,.072); }
    for(int i=0;i<4;i++) {
        float k=float(i);
        float wave=p.x*(3.1+k)*broad+key+4.06*k+.017*t;
        float drift=id==30 ? -.155*p.x : (id==32 ? .15*abs(p.x-.16)-.021 : 0.);
        float d=p.y+.063*(1.-k)+drift+broad*(.061*sin(wave)+.038*sin(.418*wave+11.));
        if(d<0.) continue;
        float wind=.019*sin(21.*d+p.x*4.);
        float ripple=strain(125.*p.x+381.*d+wind*51.);
        float scatter=noise(p*float2(69.,274.));
        float warmth=.5+.29*cos(wave)+.128*sin(13.*p.x);
        float3 sand=mix(stone,dust,warmth*(1.-.201*k));
        if(id==30) sand=mix(sand,float3(.816,.512,.311),.24);
        c=sand*(.791+.15*scatter+.081*ripple)+gold*.263*glint(d,.005);
    }
    if(id==34) {
        float x=p.x<0.?p.x+.591:p.x-.702;
        float2 q=float2(x,p.y+.103+(p.x<0.?.028:-.047));
        float shape=rod(q,float2(0,-.181),float2(0,.309),.017);
        for(int i=0;i<2;i++) {
            float side=i==0?-1.:1.;
            float2 b=float2(q.x*side,q.y+.055*side);
            float d=abs(length(b)-.064);
            shape+=soft(d-.012)*step(0.,b.x)*step(0.,b.y);
            shape+=rod(b,float2(.064,-.071),float2(.064,0.),.012);
        }
        float3 skin=float3(.034,.052,.043)+gold*glint(x+.012,.004)*.29;
        c=mix(c,skin,saturate(shape));
    }
    if(id==35) {
        float foundation=abs(abs(surface.x)-.357);
        float pillar=soft(foundation-.019)*step(.329,surface.y);
        c=mix(c,stone*.42+gold*.19*glint(foundation-.014,.002),pillar);
        c=monument(surface,c,gold,light);
    }
    return c;
}

static float3 suspension(float2 q,float3 c,float t,float pulse) {
    float3 rock=float3(.036,.078,.114);
    float3 cabin=float3(.947,.516,.146);
    {
        float x=abs(q.x);
        float deck=q.y-.445+.16*x*x;
        float line=q.y-.312+.83*x*x+2.48*x*x*x;
        float tower=soft(abs(x-.493)-.018)*step(-.419,q.y);
        float cables=soft(abs(line)-.005)+soft(abs(deck)-.011);
        float guys=soft(abs(fract(x*29.)-.5)-.058,.021)*step(.0,line)*step(deck,0.);
        c=mix(c,rock*.216,saturate(tower+cables+guys));
        c+=cabin*glint(deck,.009)*(.39+.41*strain(x*128.));
        c+=cabin*glow(float2(x-.493,q.y+.424),.021);
        // Staggered headlights and dimmer red tail lights on the far lane.
        float lamps=fract(3.21*q.x+.157*t+.051)-.5;
        float red=fract(2.12*q.x-.125*t)-.5;
        c+=float3(1.,.872,.66)*glow(float2(lamps*.311,deck+.012),.0063)*(.92+.32*pulse);
        c+=float3(1.,.115,.04)*glow(float2(red*.471,deck+.003),.008)*.91;
    }
    return c;
}

// Refraction through two traveling wave systems. Phase is shared by the
// caustics on the canopy, the holdfasts and the lettering in the water.
static float caustic(float2 p,float t) {
    float a=sin(3.*p.x+.44*t+sin(3.7*p.y+t*.28));
    float b=sin(3.9*p.y-.29*t+1.14*sin(p.x*3.51-.35*t));
    float v=.87*a+b+.34*cos((p.x-p.y)*7.22+t*.32);
    return glint(v,.16);
}
static float3 kelp(float2 p,float3 c,float t,float seed,float offset,float size,float3 tint,float depth) {
    float bend=.073*sin(4.13*p.y-1.61*offset+.43*t+seed);
    bend+=.029*sin(8.1*p.y+.51*t+seed);
    float2 uv=float2(p.x-offset-bend*(1.-.53*p.y),p.y)/size;
    if(abs(uv.x)>.253) return c;
    float x=abs(uv.x);
    float side=sign(uv.x);
    float stem=soft(x-.0042,.0026);
    float y=(uv.y-.168*x+.692*x*x+side*.019*sin(13.*x+seed+t*.71));
    float leaf=y*9.+.52*side+seed;
    float r=rand2(float2(floor(leaf),offset));
    float w=.083+.138*r;
    float u=x/w;
    float centre=fract(leaf)-.5;
    float span=.236*max(0.,sin(3.14*clamp(u,0.,1.)));
    float curl=.078*sin(x*19.+1.51*t+5.*r);
    centre+=curl;
    float blade=soft(abs(centre)-span,.029)*soft(u-1.,.033);
    float bladder=disk(float2(x-.016,(centre-.12)*.113),.008);
    float facing=.28+.52*strain(.45*t+seed+u*6.+.79*centre);
    float vein=.29*glint(centre,.032)+.27*glint(centre+span,.053);
    float3 green=mix(float3(.012,.145,.128),tint,.216);
    float3 body=green*(.389+.49*facing+vein)*(.73+.55*r);
    body+=tint*.127*(stem+bladder)*(.25+facing);
    body*=.48+.62*saturate(-p.y);
    return mix(c,body,saturate(blade+stem+bladder)*depth);
}
static float3 shoal(float2 p,float3 c,float t,float key,float size) {
    float2 v=p*float2(6.2,7.8)/size;
    v.x+=t*.327;
    float r=rand2(floor(v)+key);
    float2 f=fract(v)-.5+.41*(float2(fract(18.7*r),fract(31.2*r))-.5);
    f.y+=.072*sin(t*1.73+r*4.5);
    float tail=.066*sin(t*4.23+r*52.);
    f=rot(f,.123*sin(r*7.+t*.76));
    float body=soft(length(f*float2(1.,2.38))-.115,.013);
    float fin=soft(max(abs(f.y+tail)-.86*(f.x-.074),f.x-.173),.015)*step(.078,f.x);
    float3 silver=float3(.068,.23,.204)*glint(f.y+.018,.02);
    float3 ink=float3(.007,.063,.078);
    return mix(c,ink+silver,saturate(body+fin)*step(.64,r)*.89);
}
static float3 kelpForest(float2 p,float t,float key,float portrait,float3 hue,float light,float pulse) {
    float3 teal=mix(float3(.034,.513,.477),hue,.111);
    float3 pale=mix(float3(.728,.97,.72),hue,.228);
    float3 gold=float3(.618,.711,.304);
    float2 v=p+float2(.15,.78);
    float ray=v.x/max(.066,v.y+1.11);
    float shafts=noise(float2(ray*34.+.65*sin(t*.32),t*.144));
    float high=smoothstep(-.696,-.579,p.y);
    float wash=cloud(float2(p.x*3.8,p.y*3.7+t*.034)+key);
    float3 c=float3(.004,.038,.083)+teal*(.18+.68*wash)*exp(-1.69*v.y);
    c+=pale*(.11+.261*shafts)*exp(-abs(ray)*1.66-1.7*v.y);
    c+=gold*glow(v,.267)*(.46+.34*light);
    float ripple=caustic(float2(v.x*2.,v.y*12.),t);
    c+=pale*(.08+.28*ripple)*(1.-high);
    float spread=mix(1.,.537,portrait);
    // Aerial perspective under water, with parallax relative to the lens.
    for(int i=0;i<3;++i) {
        float j=float(i);
        float offset=(-.387-.161*j)*spread;
        c=kelp(p,c,.62*t,key+j,offset,.54+.079*j,teal,.29+.144*j);
        c=kelp(p,c,.71*t,key-j,-offset+.108,.768-.062*j,teal,.316+.15*j);
    }
    c=shoal(p+float2(t*.03,0.),c,t,key,.7);
    c+=pale*.081*shafts*exp(-abs(ray)*3.3);
    c=kelp(p,c,t,key+5.,-.612*spread,1.18,gold,.82);
    c=kelp(p,c,t,key+3.,.761*spread,1.437,pale,.93);
    c=kelp(p,c,t,key+9.,-.793*spread,1.85,teal,.94);
    float bed=p.y-.31+.204*abs(p.x)+.113*noise(float2(16.*p.x,key));
    c=mix(c,float3(.005,.019,.042)+teal*.074*wash,soft(-bed,.021));
    float2 snow=p*float2(19.,15.)+float2(.34*sin(.53*t+p.y*7.),.41*t);
    float f=rand2(floor(snow));
    float2 mote=fract(snow)-.5+(float2(fract(f*12.),fract(f*36.))-.5)*.56;
    float glimmer=.193+.279*strain(14.*f+t*.84)+pulse*.16;
    c+=pale*glow(mote,.044)*glimmer*step(.71,f);
    return c;
}

static float3 jelly(float2 p,float3 c,float t,float size,float3 dye) {
    float2 q=p/size;
    float breathe=.111*sin(1.27*t);
    q*=float2(1.+breathe,1.-breathe);
    q.x+=.074*sin(t*.62+q.y*1.12);
    float x=abs(q.x);
    float r=length(q*float2(1.,1.31));
    float bell=soft(r-1.,.018)*soft(q.y-.043*sin(q.x*19.),.021);
    float3 pink=mix(float3(.929,.354,.696),dye,.34);
    float3 aqua=float3(.134,.754,.892);
    float rim=glint(r-.974,.047);
    float folds=strain(23.*atan2(q.x,q.y-.31));
    float shine=.481*rim+.316*glint(q.y,.046)+.203*folds;
    float tendril=sin(q.x*21.+.716*sin(4.*q.y+q.x*7.-t*1.34));
    float fan=glint(tendril,.171)*soft(x-.731,.037)*soft(-q.y,.031)*exp(-abs(q.y)*1.02);
    c+=pink*bell*(.153+.342*shine)+aqua*(bell*shine+.528*fan);
    return c+pink*.169*glow(q,.817);
}
static float3 whale(float2 p,float3 c,float t) {
    float2 q=p-float2(fract(.018*t+.481)*3.1-1.55,-.503+.033*sin(.541*t));
    if(abs(q.x)>.589) return c;
    float x=q.x;
    float swim=sin(t*.83+.319);
    q.y+=.073*swim*smoothstep(.03,.471,-x)+.071*x*x;
    float u=clamp((x+.411)*1.223,0.,1.);
    float width=.116*sqrt(max(0.,1.-powr(abs(2.*u-1.),2.61)))*(.12+1.166*u);
    float torso=soft(abs(q.y)-width)*step(-.408,x)*step(x,.406);
    float fin=soft(rounded(rot(q+float2(-.061,-.124),.61),float2(.019,.105),.018));
    float dorsal=soft(rounded(rot(q+float2(.142,.053),-.521),float2(.021,.041),.019));
    float2 tail=q+float2(.411,0);
    float lobe=soft(length(rot(float2(tail.x,abs(tail.y)),.567)*float2(1.,.241))-.043);
    float3 body=float3(.011,.041,.076)+float3(.038,.163,.237)*smoothstep(-.028,.191,q.y);
    body+=.076*glint(q.y+width,.008)*smoothstep(.02,.24,u);
    c=mix(c,body,saturate(torso+dorsal+lobe));
    c=mix(c,float3(.008,.028,.042),fin);
    c+=float3(.38,.711,.77)*glow(q-float2(.231,.011),.0037);
    return c;
}
static float3 underwater(float2 p,float2 q,int id,float t,float key,float3 neon) {
    float3 aqua=float3(.018,.372,.417);
    float3 blue=float3(.039,.172,.351);
    float3 water=mix(aqua,blue,fract(float(id)*.311));
    if(id==47) water=float3(.009,.039,.109);
    float angle=atan2(p.x+.2,p.y+1.06);
    float shafts=noise(float2(angle*51.+.74*sin(t*.31),t*.167));
    float3 c=water*(.16+.83*exp(-(p.y+.47)*2.91)*(.5+shafts));
    float tide=caustic(float2(p.x*2.,p.y*6.),t);
    c+=neon*.058*cloud(p*6.+t*.053);
    c+=aqua*tide*.173*glint(p.y+.62,.106);
    float3 black=float3(.006,.025,.056);
    if(id==43) {
        c=jelly(p-float2(-.566+.031*sin(.56*t),-.314+.103*sin(t*.29)),c,t,.129,neon);
        c=jelly(p-float2(.591+.062*sin(.33*t),-.481+.081*sin(.74*t)),c,.71*t,.082,neon);
        c=jelly(p-float2(-.221+.034*sin(.26*t),.043+.063*sin(.78*t)),c,t*.65,.066,neon);
    }
    if(id==44) c=whale(p,c,t);
    if(id==46) {
        float x=abs(q.x);
        float pillar=soft(abs(x-.461)-.034)*soft(-q.y-.327);
        float base=soft(rounded(float2(x-.461,q.y-.36),float2(.071,.038),.013));
        float top=soft(rounded(float2(0.,q.y+.363),float2(.562,.043),.013))*soft(x-.56);
        float inlay=glint(abs(q.y+.364)-.027,.005);
        float3 stone=black+water*(.21+.174*strain(x*374.)+.157*tide);
        c=mix(c,stone,saturate(pillar+top+base));
        c+=neon*top*inlay*.28;
        c+=neon*glint(abs(x-.496),.007)*.17*step(-.339,q.y);
    }
    if(id==47) {
        float2 lure=p-float2(.314,-.033+.061*sin(.6*t));
        c+=float3(.164,.592,.96)*(1.13+.29*strain(t*.8))*glow(lure,.045);
        c+=.12*neon*stars(p+float2(.004*t,0.),.38*t,34.);
    }
    if(id==42 || id==46) c=shoal(p,c,t,key,1.09);
    float y=p.y-.17+.133*abs(p.x)+.054*noise(float2(p.x*9.,key));
    c=mix(c,black+water*tide*.182,soft(-y,.014));
    if(id==42) {
        float cells=p.x*13.;
        float r=rand2(float2(floor(cells),key));
        float2 d=float2(fract(cells)-.5,(y+.011)*4.7);
        d.x+=.069*sin(d.y*8.+4.*r);
        float a=abs(d.x);
        float branch=soft(a-.063,.026)*step(-.73*r,d.y);
        float offshoot=round(d.y*7.)/7.;
        float twig=abs(d.y-offshoot+.32*a);
        branch+=soft(twig-.029,.016)*soft(a-.349,.031)*step(-.66*r,d.y);
        float3 coral=mix(float3(.773,.126,.184),float3(.851,.487,.218),r);
        c=mix(c,coral*(.28+.27*tide+.17*strain(cells*11.)),saturate(branch)*soft(d.y-.03,.2));
    }
    return c;
}

// Folded paper. The bridle, tail and shadow share the rotation of the spars.
static float3 paperKite(float2 uv,float3 c,float2 position,float size,float aspect,
                        float t,float seed,float3 paper,float haze) {
    float phase=t*.49+seed;
    float angle=.193+.297*sin(phase)+.083*sin(2.61*phase);
    float2 wind=float2(.051*cos(phase*.715),.023*sin(phase*1.13));
    float2 centre=position+wind;
    float2 d=(uv-centre)*float2(aspect,1.);
    float2 v=rot(d,angle)/size;
    float aa=clamp(.00097/size,.005,.106);
    float3 edge=float3(.982,.701,.388);
    float3 muslin=float3(.986,.858,.659);
    float3 sky=c;
    if(uv.y>centre.y) {
        float f=saturate((uv.y-centre.y)/max(.06,1.-centre.y));
        float anchor=(position.x<.5?.227:.782);
        float path=mix(centre.x,anchor,f)+f*(1.-f)*.16*cos(phase*.57);
        c=mix(c,muslin,.39*glint((uv.x-path)*aspect,.00085));
    }
    if(abs(v.x)<2.1 && v.y>=.86 && v.y<5.84) {
        float y=v.y-.86;
        float sail=.083*y+.199*y*sin(2.93*y-4.1*phase);
        float x=v.x-sail;
        float width=.047+.024*cos(3.179*y-3.*phase);
        float band=soft(abs(x)-width,aa*.76);
        float bow=soft(abs(x)-.201,aa)*soft(abs(fract(y*1.32+.2)-.5)-.381*abs(x),aa);
        c=mix(c,mix(edge,paper,strain(6.1*y-3.*phase)),max(bow,band)*smoothstep(0.,.37,4.98-y));
    }
    if(abs(v.x)<.78 && abs(v.y)<1.05) {
        float x=abs(v.x);
        float border=x+max(-.882*v.y,.676*v.y)-.653;
        float cloth=soft(border,aa);
        float billow=sin(5.9*x+.67*cos(phase))*.107;
        float3 silk=mix(paper,muslin,.16+.61*soft(abs(v.y+.234*x)-.091,aa));
        silk*=.771+.24*step(0.,v.x)+billow+.062*strain(v.y*68.+x*33.);
        silk+=edge*(.418*glint(border,aa*2.)+.171*glint(min(x,abs(v.y)),aa));
        c=mix(c,silk,cloth);
    }
    return mix(c,sky,haze);
}

static float3 kiteCoast(float2 p,float3 c,float t,float aspect,float key,float3 dye,float pulse) {
    float2 uv=float2(p.x/aspect+.5,p.y+.692);
    float n=smoothstep(.64,1.21,aspect);
    float3 ochre=float3(1.,.437,.126);
    float3 silk=mix(float3(.838,.074,.053),dye,.136);
    float3 slate=float3(.013,.109,.152);
    float bank=cloud(float2(p.x*3.+t*.016,p.y*13.3+key));
    c+=float3(.771,.519,.343)*.43*glint(p.y+.117*bank-.061,.136);
    float sea=p.y-.081;
    if(sea>0.) {
        float shimmer=noise(float2(67.*p.x,391.*sea+t*.938))*.37+noise(float2(14.*p.x,150.*sea+t*.465))*.63;
        float crest=glint(sea-.058-.006*sin(6.*p.x+t*.82),.0072);
        c=mix(slate,float3(.497,.761,.764),shimmer*.84+.137);
        c+=float3(1.,.86,.737)*(.29*crest+glint(p.x-.31*aspect+.146*(shimmer-.5),.123)*.87*shimmer);
    }
    for(int i=0;i<6;i++) {
        float k=float(i);
        float r=rand2(float2(k,key));
        float2 centre=float2(.082+.176*k,.605+.131*r+.027*cos(k));
        if(i==4) centre.x=.691;
        float3 ink=i%2==0 ? float3(.068,.333,.538) : ochre;
        c=paperKite(uv,c,centre,.011+.017*r,aspect,t*.812,1.61*k,ink,.22+.22*r);
    }
    c=paperKite(uv,c,float2(.129,.191),.042+.022*n,aspect,t*.88,1.84,ochre,.128);
    c=paperKite(uv,c,float2(.823,.241),(.045+.083*n)*(1.+.017*pulse),aspect,t,.023,silk,.025);
    for(int i=0;i<3;i++) {
        float r=float(i);
        float x=uv.x*5.6+.381*r;
        float hill=.821+.061*r+.032*sin(x*1.041+1.21*r)-.127*abs(uv.x-.5)+.023*noise(float2(x*2.,r));
        float grass=noise(float2(x*111.+sin(t*.45+x),r))*.016;
        c=mix(c,slate*(1.69-.63*r)+ochre*(.319-.119*r),soft(hill-uv.y-grass));
        c+=ochre*.163*glint(hill-uv.y-grass,.003);
    }
    return c;
}

// Stone in drifting banks of vapour. The far stacks are seen through more
// air and travel less than the nearby ledge. A single stream leaves its lip.
static float3 skyGarden(float2 p,float3 c,float t,float aspect,float key,float3 dye,float pulse) {
    float2 uv=float2(p.x/aspect+.5,p.y+.692);
    float3 mist=mix(float3(.987,.693,.522),dye,.137);
    float3 blue=float3(.124,.171,.316);
    float3 pine=float3(.044,.084,.112);
    float3 sun=float3(.984,.633,.296);
    if(uv.y<.318) return c;
    float clouds=cloud(p*float2(3.72,9.65)+float2(t*.036,key));
    c=mix(c,mist,.68*smoothstep(.61,.971,uv.y+.23*(clouds-.42)));
    const float4 map[]={
        float4(.344,.719,.077,.70),float4(.609,.59,.061,.64),float4(.971,.516,.101,.49),
        float4(.121,.832,.194,.319),float4(.795,.686,.247,.057)};
    for(int i=0;i<5;i++) {
        float4 m=map[i];
        float k=float(i);
        float radius=m.z*min(1.,aspect*.982);
        float bob=.021*sin(.189*t+1.914*k);
        float2 location=m.xy+float2((1.-m.w)*.049*sin(k+t*.109),bob);
        float2 q=(uv-location)*float2(aspect,1.)/radius;
        if(abs(q.x)>1.21 || q.y<-.92 || q.y>2.17)continue;
        float aa=.0013/radius;
        float3 base=c;
        float h=noise(float2(5.73*q.x,k+.3));
        float grain=noise(q*float2(81.,77.)+k);
        float ribs=cloud(float2(q.x*17.+.61*q.y,1.46*q.y+key));
        float face=noise(float2(q.x*63.+2.*q.y,9.*q.y));
        float top=-.111*h-.072*ribs+.113*q.x*q.x-.031*grain;
        float foot=.977-.48*abs(q.x)+.33*(h-.5)+.291*(ribs-.5)-.179*q.x*q.x;
        if(i==0 || i==3) foot=.394-.073*q.x+.209*(h-.5)+.116*(ribs-.5);
        if(i==2) foot=.76-.43*q.x+.207*ribs-.61*glint(q.x+.051,.191);
        if(i==1) foot+=.394*glint(q.x-.41,.241);
        float contour=max(max(top-q.y,q.y-foot),abs(q.x+.109*q.y)-1.031+.546*q.y+.126*(ribs-.5));
        float3 chalk=mix(blue,pine,.28+.58*ribs);
        chalk*=.36+.41*face+.65*grain+.281*strain(95.*q.y+6.*ribs);
        chalk+=mist*.53*glint(q.y-top,.095)*smoothstep(.343,.766,ribs);
        chalk+=sun*.256*max(0.,-q.x)*(.76+.48*grain);
        float trees=forest(q-float2(0.,top+.024),k*.97,.086,key+k);
        c=mix(c,pine*(.71+.38*face),trees*soft(abs(q.x)-.931,aa));
        c=mix(c,chalk,soft(contour,aa));
        c+=sun*.443*glint(q.y-top,aa*1.38)*soft(abs(q.x)-.976,aa);
        if(i==4) {
            // A lone wind-bent cedar. Light catches the upper canopy.
            float2 trunk=q-float2(.192,-.095);
            float x=trunk.x+.093*sin(trunk.y*5.86);
            c=mix(c,pine,soft(abs(x)-.024,aa)*soft(abs(trunk.y+.206)-.207,aa));
            float bend=.037*sin(t*.63+q.x*4.);
            float canopy=length((trunk-float2(.079+bend,-.448))*float2(.69,1.32))-.187;
            canopy+=.133*(grain-.54)+.166*(ribs-.5);
            c=mix(c,pine+sun*(.092+.123*h),soft(canopy,aa));
            c+=sun*.228*glint(canopy,aa*2.)*step(trunk.y,-.477);
            float vertical=max(0.,q.y+.071);
            float flow=q.x+.335-.076*vertical*vertical+.013*sin(t*.813+5.*vertical);
            float width=.051+.016*vertical;
            float water=soft(abs(flow)-width,aa)*soft(top-q.y,aa);
            float surf=noise(float2(flow*198.,q.y*18.-t*9.15));
            c=mix(c,mist*.83+.18,water*(.367+.42*surf+.067*pulse)*exp(-vertical*.74));
            c+=mist*.387*glint(flow,.039+.14*vertical)*smoothstep(.74,1.3,vertical);
        }
        c=mix(c,base,m.w);
    }
    float air=cloud(p*float2(4.,12.)+float2(.05*t,3.144));
    c=mix(c,mix(blue,mist,.26+.51*clouds),smoothstep(.811,1.08,uv.y+.195*(air-.457)));
    return c;
}

static float3 air(float2 p,float3 c,int id,float t,float key,float3 dye,float pulse,float aspect) {
    float3 stone=float3(.045,.045,.098);
    if(id==59) {
        float knot=noise(float2(p.y*16.,t*.331));
        float d=abs(p.x+.314+.113*knot+.014*noise(p*73.));
        float charged=.163+.718*powr(abs(sin(t*.471)),12.);
        c+=float3(.434,.596,.983)*(glint(d,.004)+.32*glint(d,.073))*charged;
        float cloudBank=cloud(p*float2(3.,7.)+float2(key+t*.053,key));
        c=mix(c,stone,soft(cloudBank+p.y*.38-.411,.136)*.46);
    }
    if(id==58) return skyGarden(p,c,t,aspect,key,dye,pulse);
    if(id==55) return kiteCoast(p,c,t,aspect,key,dye,pulse);
    if(id==56) {
        float2 q=rot(p,.26);
        float x=q.x-fract(t*.036)*2.826+1.413;
        float y=q.y+.512;
        float width=.002-.027*min(0.,x);
        float wake=glint(abs(y)-.006,width)*step(x,0.)*exp(min(0.,x*1.513));
        c+=float3(.94,.641,.511)*wake*(.68+.21*noise(p*19.+key));
        float body=rod(float2(x,y),float2(-.027,0),float2(.038,0),.004);
        float wing=rod(float2(x,abs(y)),float2(.012,0),float2(-.011,.034),.003);
        c=mix(c,stone,saturate(body+wing));
    }
    return c;
}

// Six distinct viewing positions. The letters sit in front of the wood
// and metal, attached to the glass by a second, lightly offset reflection.
static float3 pane(float2 p,float2 uv,float3 c,int id,float t,float aspect,float light,float3 dye) {
    float3 frame=float3(.011,.016,.029);
    float3 brass=float3(.771,.464,.191);
    float x=abs(uv.x-.5), h=abs(uv.y-.457);
    float mask=0., rim=0.;
    float2 glass=float2((uv.x-.5)*aspect,uv.y);
    if(id==48) {
        float d=min(abs(x-.382),abs(uv.y-.136));
        mask=soft(d-.009);
        rim=glint(d-.013,.003);
        c*=.63;
        c+=.152*dye*glint(uv.x+uv.y*.19-.694,.046);
        c+=.51*rainGlass(glass,t,dye);
    }
    if(id==49) {
        float d=min(abs(x-.388),abs(uv.y-.11));
        mask=soft(d-.014);
        rim=glint(d-.018,.003);
        float counter=uv.y-.812+.017*uv.x;
        float2 cup=glass-float2(-.29*aspect,.717);
        float side=rounded(cup,float2(.071-.117*cup.y,.069),.029);
        float handle=abs(length(cup-float2(.066,-.007))-.038)-.007;
        float plate=length((cup-float2(0,.064))*float2(1.,7.))-.129;
        mask=max(mask,soft(min(min(side,handle),plate)));
        rim+=glint(side,.003)+glint(abs(cup.y+.057),.003)*step(abs(cup.x),.074);
        float steam=glint(cup.x+.018*sin(cup.y*31.+t),.024)*step(cup.y,-.071)*exp(min(0.,(cup.y+.07)*11.));
        c=mix(c,brass*(.06+.074*strain(11.*uv.x)),soft(-counter));
        c+=brass*(.21*steam+.22*glint(counter,.006));
        float2 pendant=glass-float2(-.356*aspect,.164);
        mask+=soft(abs(pendant.x)-.003)*step(pendant.y,0.);
        mask+=soft(rounded(pendant,float2(.051+.54*pendant.y,.033),.012));
        c+=brass*glow(pendant-float2(0,.041),.069)*.91;
    }
    if(id==50) {
        float d=rounded(uv-float2(.5,.441),float2(.442,.374),.083);
        mask=soft(-d);
        rim=.95*glint(d-.021,.004)+.65*glint(d+.012,.003);
        float pulse=fract(p.x*.51+t*.176);
        c+=float3(.973,.228,.111)*glow(float2(pulse-.52,uv.y-.691),.028);
        c+=dye*.28*glint(uv.y-.673,.012)*smoothstep(.079,.411,pulse);
        frame+=.069*dye*glint(d-.044,.021);
    }
    if(id==51) {
        float roof=abs(uv.y-.033-x*.49);
        float d=min(abs(x-.383),min(roof,abs(uv.y-.732)));
        mask=soft(d-.006);
        rim=.48*glint(d-.009,.003);
        // A pair of hanging planters and soft leaves inside the glass.
        float pot=rounded(float2(x-.414,uv.y-.346),float2(.031,.04),.018);
        mask+=soft(pot)+soft(abs(x-.414)-.0016)*soft(uv.y-.312);
        float2 vine=float2(x-.418+.023*sin(11.*p.y),p.y+.364);
        float leaf=length(float2(vine.x+.018*sign(sin(vine.y*97.)),(fract(vine.y*15.)-.5)*.046))-.019;
        mask+=soft(leaf)*soft(abs(vine.y-.23)-.21);
        c=mix(c,float3(.012,.193,.176),.27);
    }
    if(id==52) {
        // Raise the blind into a narrow stack. Only a little of the hardware
        // remains at the lower edge of the frame as the light rises.
        float stack=.117+.019*strain(t*.26)-.018*light;
        float z=min(uv.y,1.13-uv.y);
        float row=fract(z*27.);
        float rail=soft(z-stack);
        float cord=soft(abs(x-.425)-.0018);
        mask=saturate(cord+rail);
        rim=rail*(.12+.43*glint(row-.196,.071));
        frame+=dye*glint(row-.232,.246)*.12*rail;
        float split=smoothstep(-.31,.22,p.x);
        float3 pool=mix(float3(.059,.433,.535),float3(.627,.067,.28),split);
        c=c*.59+pool*.137;
        c+=pool*glint(x-.45,.071)*(.439+.166*strain(t*.48));
        c+=.34*bokeh(glass*float2(7.,9.),13.,pool,brass)*smoothstep(.219,.48,x);
        float tube=abs(x-.459);
        c+=pool*(.768*glint(tube,.004)+.418*glint(tube,.04))*soft(h-.288);
    }
    if(id==53) {
        float d=rounded((uv-.5)*float2(1.,.92),float2(.455,.36),.183);
        mask=soft(-d);
        rim=.47*glint(d-.023,.005);
        frame+=.172*exp(-abs(d-.036)*45.);
        float u=uv.x-.633;
        float wing=uv.y-.743+.193*u;
        float airfoil=soft(abs(wing)-.012-.158*u)*step(0.,u);
        float3 alloy=frame+dye*.097+brass*glint(wing+.011+.128*u,.009)*.274;
        c=mix(c,alloy,airfoil);
        c+=float3(.971,.067,.018)*glow((uv-float2(.633,.743))*float2(aspect,1.),.011)*(.39+.51*strain(t*1.29));
    }
    return mix(c,frame,saturate(mask))+.56*brass*rim;
}

static float3 foliage(float2 p,float3 c,int id,float t,float3 gold) {
    float3 petal=id==13 ? float3(1.,.54,.65) : id==16 ? float3(1.,.87,.54) : gold;
    for(int i=0;i<3;i++) {
        float layer=float(i)+1.;
        float2 uv=p*(11.-2.*layer)+float2(sin(t*.26+layer)*.429,(id==13?-.173:.094)*t*layer);
        float key=rand2(floor(uv));
        float2 q=fract(uv)-.5+.48*(float2(fract(key*47.),fract(key*71.))-.5);
        q=rot(q,t*.438+key*31.);
        float m=step(.604,key);
        if(id==12 || id==16) {
            float shimmer=glow(q,.019*layer)*soft(length(q)-.202,.047)*(.55+.45*sin(t*1.24+key*12.));
            c+=petal*shimmer*m*1.24;
            if(id==16) {
                float seed=soft(length(float2(q.x,q.y*.44))-.024,.008);
                c+=petal*m*seed*.319;
            }
        } else {
            float2 leaf=float2(q.x,(q.y+.019*sin(q.x*25.))*(id==14?4.:1.7));
            float opacity=(id==13?.731:.319)*smoothstep(.011,.56,abs(p.x));
            float shade=soft(length(leaf)-.039*layer,.011);
            c=mix(c,petal,opacity*m*shade);
        }
    }
    return c;
}

static float3 flock(float2 p,float3 c,float t,float seed,float size){
    float2 q=float2(p.x+.044*t,p.y+.29);
    float index=floor(q.x*8.);
    float f=rand2(float2(index,seed));
    float2 b=float2((fract(q.x*8.)-.5)*.125,q.y+.124*sin(index*1.3+t*.64));
    float w=abs(b.x);
    float angle=sin(t*3.3+f*31.);
    float y=b.y+w*angle-cos(w*139.)*.003;
    return mix(c,float3(.015,.018,.04),step(w,.023*size)*step(abs(y),.0016*size)*step(.23,f));
}

static float3 water(float2 p,float3 c,float t,float sun,float3 tint,float seed,thread float2& jitter,int id){
    float inv=1./max(.015,p.y+.012);
    float2 plane=float2(p.x*inv*1.6,inv*2.8-t*.63);
    float wave=cloud(plane+float2(t*.26,seed));
    float ridge=noise(plane*float2(3.,6.)+float2(0,t*1.71));
    float glimmer=smoothstep(.53,.86,wave*.52+.48*ridge);
    float v=(wave-.5)*.18+(ridge-.5)*.047;
    jitter=float2(v*.34,v)*(.38+p.y*2.9);
    float highlight=exp(-abs(p.x-sun+v)*inv*3.85);
    float3 surface=c*(.39+wave*.31)+tint*(.125*ridge+.024);
    surface+=float3(1.,.71,.34)*highlight*(.21+1.25*glimmer);
    if(id>=6 && id<=11 && id!=9) {
        surface*=.641;
        if(id==6) {
            float crosswalk=step(.49,fract(p.x*inv*2.7))*step(.17,p.y)*step(p.y,.25);
            surface+=.146*crosswalk*(.51+wave);
        }
        if(id==10 || id==11) {
            float lane=glint(abs(p.x*inv)-1.341,.081)*smoothstep(.03,.159,p.y);
            float beam=glint(fract(.311*inv+.119*t)-.5,.053);
            surface+=tint*lane*(.512+.37*beam);
        }
        surface+=tint*.31*exp(-abs(abs(p.x)-.32+v)*19.);
    }
    return surface;
}

// The same homography can carry a bent neon tube, an enamel motorway board,
// a pleated festival sail, an LED wall or a distressed phosphor monitor.
static float3 signFrame(float2 p,float3 c,float3 neon,float signal,float t,int id) {
    float2 rim=abs(p);
    float2 d=float2(.492,.409);
    float radius=id==6?.072:id==23?.087:.011;
    float3 metal=float3(.019,.024,.038);
    if(id==19) {
        float peak=.071*smoothstep(.34,.49,rim.x)+.058*strain(13.*p.x);
        float canopy=max(rim.x-.499,abs(p.y+.44*peak)-.356-peak*.51);
        float poles=soft(abs(rim.x-.489)-.005)*soft(-p.y-.443);
        c=mix(c,metal,poles);
        float3 silk=mix(float3(.179,.047,.053),neon,.138);
        float fold=strain(34.*p.x+1.17*sin(p.y*5.+t*.43));
        c=mix(c,silk*(.49+.41*fold),soft(canopy)*.784);
        return c+float3(.988,.61,.29)*glint(canopy,.004)*(.53+.36*signal);
    }
    if(id==11) d=float2(.473,.362);
    float edge=rounded(p,d,radius);
    float3 tube=id==8 ? float3(.949,.171,.032) : neon;
    if(id==6) tube=mix(float3(.147,.796,.886),neon,.322);
    if(id==11) tube=float3(.964,.603,.211);
    if(edge>0.) {
        float pole=soft(abs(rim.x-.441)-.005)*step(.0,p.y);
        float chains=soft(abs(rim.x-.376)-.0018)*step(p.y,0.);
        float brace=soft(abs(rim.x-.441)-.04)*step(.918,fract((p.y+.5*rim.x)*31.))*step(.0,p.y);
        if(id==11) chains=0.;
        c=mix(c,metal,saturate(pole+chains+brace));
        return c+tube*(.148+.117*signal)*glint(edge,.031);
    }
    float2 cell=fract(p*float2(186.,106.))-.5;
    float led=exp(-dot(cell,cell)*12.);
    float3 panel=float3(.007,.014,.036)+(.038+.025*signal)*tube*(1.+led);
    if(id==6) {
        panel+=tube*glint(edge+.014,.004)*.96;
        panel+=tube.zyx*glint(edge+.034,.004)*.613;
        panel+=tube*glint(edge+.014,.03)*.312;
    } else if(id==8) {
        float hazard=step(.48,fract(19.*p.x+8.*p.y))*step(-.041,edge);
        panel+=tube*.432*hazard;
        panel+=.105*noise(p*231.);
        panel*=.52+.48*noise(p*float2(6.,15.));
    } else if(id==11) {
        float2 tile=abs(fract(p*float2(31.,13.))-.5);
        panel+=float3(.028,.189,.151)*soft(max(tile.x,tile.y)-.451,.042);
        panel+=tube*glint(edge+.011,.004)*.67;
        float corner=disk(rim-float2(.448,.331),.008);
        panel+=.37*corner;
    } else if(id==23) {
        panel+=tube*.132*glint(edge+.044,.021);
        panel+=.061*noise(p*float2(51.,183.));
        panel*=.9+.1*strain(p.y*576.);
    } else {
        panel+=tube*(.32+.22*signal)*glint(edge+.009,.003);
        panel+=tube*.109*glint(edge+.026,.002);
    }
    if(id==18 || id==23) {
        // A dim moving trace also keeps an instrumental stage occupied.
        float amp=(.074+.088*signal)*exp(-17.*p.x*p.x);
        float y=p.y-.207-.032*sin(t*.61+7.*p.x);
        float a=sin(17.*p.x-.93*t)+.61*sin(33.*p.x+.44*t);
        float dashes=.69+.31*strain(p.x*217.);
        panel+=tube*glint(y-amp*a,.008)*dashes*.201;
        panel+=tube*glint(y+.39*amp*a,.019)*dashes*.107;
    }
    panel=mix(panel,float3(.18,.21,.23)+tube*.073,step(-.003,edge));
    return mix(c,panel,id==18?.763:.891);
}

// Distant tile roofs graduate into the hills before the main lintel. A
// translucent noren carries the type, leaving only the hem free to move.
static float3 pagoda(float2 p,float3 c,float3 ink,float r) {
    p/=r;
    if(abs(p.x)>.134 || abs(p.y)>.4) return c;
    float x=abs(p.x);
    float d=soft(x-.003)*step(-.375,p.y);
    float windows=0.;
    for(int i=0;i<4;++i) {
        float k=float(i), width=.053+.015*k;
        float y=p.y+.283-.067*k;
        float u=x/width;
        float roof=.026-.038*u+.024*u*u*u;
        d+=soft(max(u-1.,abs(y+roof)-(.012-.003*u)),.004);
        d+=soft(max(x-.61*width,abs(y-.016)-.029));
        windows+=soft(max(x-.52*width,abs(y-.013)-.006))*step(.44,fract(p.x*91.));
    }
    return mix(c,ink,saturate(d))+.173*float3(1.,.55,.22)*windows;
}
static float3 lantern(float2 p,float width,float phase,float3 c,float3 fire,float level) {
    // Local coordinates begin at the nail, so the silk, cap, cord and
    // tassel all swing together. The two lanterns have different periods.
    float2 q=rot(p,.046*sin(phase)+.014*sin(phase*2.17));
    float cord=soft(abs(q.x)-.0013)*step(0.,q.y);
    q.y-=width*3.12;
    q/=width;
    float radius=length(q*float2(1.,.77));
    if(radius>4.6) return c;
    float3 metal=float3(.045,.019,.024);
    c=mix(c,metal,cord*soft(q.y));
    float cap=soft(rounded(float2(q.x,abs(q.y)-1.205),float2(.484,.106),.03),.025);
    float shine=glint(q.x+.191,.162);
    float fringe=soft(abs(q.x+.017*sin(phase+4.*q.y))-.104,.022)*soft(abs(q.y-1.64)-.34,.024);
    c=mix(c,metal+float3(.194,.063,.017)*shine,saturate(cap+fringe));
    float bulb=soft(max(radius-1.,abs(q.y)-1.138),.023);
    float ribs=strain(51.*q.y+2.1*q.x*q.x*q.y);
    float seam=powr(strain(12.*asin(clamp(q.x,-.995,.995))),9.);
    float paper=1.-.52*radius*radius-.068*ribs-.115*seam;
    float3 silk=mix(fire,float3(.66,.068,.04),saturate(.35*radius+.09));
    silk+=float3(.47,.51,.34)*exp(-dot(q,q)*1.8);
    c=mix(c,silk*paper*(.61+.48*level),bulb);
    return c+fire*(.71*level+.11)*exp(-radius*1.02)*smoothstep(0.,1.,4.6-radius);
}
static float3 gate(float2 sky,float2 q,float t,float key,float portrait,float3 dye,
                   float light,float pulse,float answer,float reprise) {
    float3 gold=float3(.96,.48,.18);
    float3 fire=mix(float3(.97,.222,.047),dye,.21);
    float3 ink=float3(.021,.027,.053);
    float mist=cloud(sky*float2(2.3,9.)+float2(key,.019*t));
    float3 c=mix(ink,float3(.321,.43,.462),smoothstep(-.61,.076,sky.y+.134*mist));
    c+=.14*dye*mist+.24*stars(sky,t,52.);
    float2 moon=sky-float2(.47-.21*portrait,-.592);
    c+=float3(.86,.73,.47)*(.27*glow(moon,.146))*(1.-.72*mist);
    for(int i=0;i<3;++i) {
        float j=float(i);
        float h=sky.y+.072+.244*noise(float2(sky.x*(4.+j)+key,29.*j))-.064*j;
        h+=.017*noise(float2(sky.x*73.,j));
        float3 ridge=mix(ink,c,.68-.244*j);
        c=mix(c,ridge,soft(-h,.006));
        if(i==1) c=pagoda(sky-float2(.777-.423*portrait,.011),c,ridge*.7,.77);
    }
    float waterline=exp(-abs(sky.y)*13.);
    c+=waterline*mix(float3(.14,.244,.19),gold,.45)*(.35+.86*mist);
    float x=abs(q.x);
    float lintel=.402+.25*powr(min(x,1.),3.);
    float roof=q.y+lintel;
    float warmth=.38+.25*light+.17*pulse;
    float beam=soft(rounded(float2(q.x,roof),float2(.656,.033),.006));
    float rail=soft(rounded(float2(q.x,q.y+.343),float2(.581,.016),.004));
    float post=soft(abs(x-.488)-(.025+.006*q.y))*step(-.406,q.y);
    float footing=soft(rounded(float2(x-.488,q.y-.320),float2(.036,.056),.005));
    float joint=soft(rounded(float2(x-.488,q.y+.391),float2(.05,.025),.004));
    float grain=noise(float2(q.x*397.,q.y*7.));
    float3 lacquer=float3(.159,.024,.019)*(.59+.56*grain)+ink*.72;
    lacquer+=fire*glint(x-.47,.012)*(.14+.45*warmth);
    lacquer+=fire*warmth*glint(q.y+.337,.078)*.18;
    c=mix(c,lacquer,saturate(beam+rail+post+joint));
    float edge=glint(roof+.015,.003)*step(x,.657)+glint(q.y+.332,.002)*step(x,.58);
    edge+=glint(abs(q.y-.321)-.036,.0016)*footing;
    c=mix(c,ink*.77,saturate(footing+beam*step(roof,-.018)));
    c+=gold*edge*(.31+.13*grain);
    float tile=abs(fract(q.x*29.)-.5)*.044;
    float braid=glint(abs(roof+.001)+tile-.017,.0021);
    c+=gold*braid*beam*.331;
    c+=gold*.511*glint(abs(q.y+.328)-.023,.002)*post;
    float silk=sin(q.x*52.+.23*sin(q.y*8.+t*.77))+.41*sin(87.*q.x+.21*t);
    float panel=fract(q.x*6.+.5);
    float hem=.304+.008*silk+.014*strain(q.x*21.+t*.8);
    float fade=soft(x-.451,.003)*soft(q.y-hem,.002)*step(-.326,q.y);
    float3 fabric=mix(ink,dye,.11)+.024*silk+.022*grain;
    fabric+=fire*glint(x-.446,.08)*(.135+.163*warmth);
    fabric+=gold*glint(q.y-hem+.015,.0016)*.34;
    fabric+=.055*dye*powr(strain(q.x*168.+.1*silk),6.);
    // Embroidered fan on the right of the hanging cloth. Its hinge
    // survives a vocal gap and its opening follows the section envelope.
    float2 fold=(q-float2(.269,.273))*float2(mix(1.69,.81,portrait),1.);
    float radius=length(fold);
    float angle=atan2(fold.x,-fold.y)+.33;
    float opening=.782+.298*light+.029*pulse;
    float sector=soft(abs(angle)-opening,.014)*soft(radius-.196,.003);
    float spokes=powr(strain(angle*31./opening),5.);
    float embroidery=spokes*smoothstep(.023,.171,radius)*.39;
    embroidery+=glint(radius-.182,.002)+.537*glint(radius-.167,.002);
    fabric+=gold*sector*embroidery*.241;
    fabric*=.76+.24*smoothstep(.0,.027,panel);
    c=mix(c,fabric,fade*(.72+.119*silk));
    c+=gold*soft(abs(q.y+.311)-.0015)*fade*.27;
    // A warmer second lamp answers the hook, then recedes on the return.
    float echo=answer*(1.-reprise)*(.12+.53*pulse)+.29*light;
    float spread=1.-.61*portrait;
    float ratio=mix(1.73,.49,portrait);
    c=lantern((q-float2(.554,-.434+.081*portrait))*float2(ratio,1.),.075*spread,.83*t+key,c,fire,warmth+.16*reprise);
    c=lantern((q-float2(-.552,-.432+.054*portrait))*float2(ratio,1.),.053*spread,.68*t+4.,c,fire,.08+.92*echo);
    return c;
}

// One bent rachis with tapered, split pinnae. The stem is continuous, and
// wind bends the outer third more than the base.
static float palmLeaf(float2 p,float length,float incline,float sag,float phase) {
    float2 q=rot(p,-incline)/length;
    float u=q.x;
    if(u<-.04 || u>1.05) return 0.;
    q.y-=u*u*(sag+.042*sin(phase+2.*u));
    float y=abs(q.y), k=q.y<0.?.44:.91;
    float stalk=soft(y-.013*(1.-u),.005);
    float v=u-y*k+.017*sin(11.*u+phase);
    float leaf=v*28.;
    float blade=fract(leaf);
    float rip=fract(33.73*fract(floor(leaf)*.317+incline));
    float reach=(.017+.135*max(0.,sin(3.14*clamp(v,0.,1.))))*(.79+.24*rip);
    float tip=soft(y-reach,.006)*soft(abs(blade-.5)-.47+.26*y/max(.03,reach),.079);
    return max(stalk,tip*soft(-v,.012))*soft(u-1.,.009);
}
static float3 palm(float2 p,float3 c,float t,float key,float size,float3 ink) {
    p/=size;
    float swing=.014*sin(t*.55+key);
    p.x-=swing*(1.-saturate(1.61*p.y));
    float x=p.x-.11*p.y-.24*p.y*p.y;
    float trunk=soft(abs(x)-.019-.019*p.y)*step(0.,p.y);
    float ribs=strain(126.*p.y+8.*x);
    c=mix(c,ink*(.64+.24*ribs)+float3(.2,.094,.033)*glint(x+.022,.009),trunk);
    if(abs(p.x)>.51 || abs(p.y)>.54) return c;
    float leaves=0., rim=0.;
    for(int i=0;i<10;++i) {
        float j=float(i/2);
        float side=i%2==0?1.:-1.;
        float angle=-1.19+j*.55+.078*sin(key+i*7.);
        float len=.421-.037*abs(j-1.6)+.047*sin(17.*i+key);
        float2 f=float2(p.x*side,p.y);
        float phase=t*.655+13.*i;
        float blade=palmLeaf(f,len,angle+.038*sin(phase),.57-.11*j,phase);
        leaves=max(leaves,blade);
        rim=max(rim,blade*(.17+.15*sin(7.*p.x+t*.45+i)));
    }
    return mix(c,ink+float3(.23,.23,.048)*rim,leaves);
}
static float3 cove(float2 p,float t,float key,float portrait,float3 dye,float sun,float light,float aspect) {
    float3 deep=float3(.035,.105,.187);
    float3 heat=mix(float3(.932,.396,.186),dye,.19);
    float cloudBank=cloud(p*float2(2.9,10.)+float2(t*.017,key));
    float veil=noise(p*float2(6.,43.)+float2(.035*t,key));
    float layer=smoothstep(-.67,-.023,p.y);
    float3 c=mix(deep,float3(.246,.56,.568),layer);
    c=mix(c,heat,smoothstep(-.29,.059,p.y+.17*(cloudBank-.3)));
    c+=.084*float3(.75,.58,.43)*cloudBank;
    c+=.122*dye*veil*layer;
    float2 ray=p-float2(sun,-.089);
    ray.x*=aspect/max(.92,aspect);
    float mist=(.44+.56*veil)*(.8+.26*light);
    c+=float3(1.,.696,.308)*(.746*disk(ray,.064)+.52*glow(ray,.197))*mist;
    float3 ink=float3(.012,.053,.069);
    for(int i=0;i<3;++i) {
        float j=float(i);
        float h=noise(float2(p.x*(6.+j*1.77)+key,17.*j));
        float coast=.077*h+.113*smoothstep(.03,.717,abs(p.x))-.052*j;
        coast+=.007*noise(float2(p.x*112.,j));
        float b=smoothstep(.16,.51,abs(p.x-sun));
        float z=p.y+coast*(.36+.64*b);
        float3 stone=mix(ink,c,.539-.236*j);
        stone+=heat*.15*glint(z,.002);
        c=mix(c,stone,soft(-z,.003));
    }
    float extent=mix(.895,.465,portrait);
    c=palm(p-float2(extent*.97,-.345-.115*portrait),c,t,key+1.,.69-.201*portrait,ink*1.4);
    c=palm(p-float2(.864*extent,-.518-.061*portrait),c,t,key,.924-.429*portrait,ink*.52);
    return c;
}

// Velvet Theatre. Room coordinates are fractions of picture height.
// The grand uses a single local elevation, including its contact points.
// Reflect each leg about its own wheel rather than flipping the whole stage.
static float3 pianoLeg(float2 p,float3 c,float3 brass,float width,float aa) {
    float y=abs(p.y);
    float blur=aa+max(0.,-p.y)*.047;
    float turn=smoothstep(.024,.315,y);
    float halfWidth=width*(.38+.58*turn+.22*step(.292,y));
    float side=abs(p.x)-halfWidth;
    float leg=soft(max(side,max(.022-y,y-.374)),blur);
    float3 ebony=float3(.009,.009,.017)+brass*(.153*glint(p.x+halfWidth*.82,.0025)
           +.051*glint(p.x-halfWidth*.56,.004));
    ebony+=brass*glint(y-.286,.002)*.22;
    float ferrule=soft(max(abs(p.x)-width*.63,abs(y-.037)-.014),blur);
    float wheel=soft(length(float2(p.x+.004,y-.014))-.014,blur);
    float3 metal=brass*(.05+.26*glint(p.x+.006,.008)+.49*glint(p.x+.009,.0017));
    float3 part=mix(c,ebony,leg);
    part=mix(part,metal,max(ferrule,wheel));
    return mix(c,part,p.y>=0.?1.:.65*exp(6.*p.y));
}

static float3 concertGrand(float2 p,float3 c,float3 key,float3 bounce,float aa,float gleam) {
    if(p.y>1.053 || p.y<-.57 || p.x<-.44 || p.x>1.055) return c;
    const float3 black=float3(.007,.006,.014);
    float3 brass=key*gleam;
    // A small three-quarter turn exposes the full span of the keyboard.
    p.x+=.067*(1.-smoothstep(-.18,.40,p.x));
    float x=p.x;
    // The music bench is offset to leave space for the pianist.
    if(x<.059) {
        float2 seat=p-float2(-.137,.087);
        for(int i=0;i<4;i++) {
            float k=float(i&1),z=float(i>>1);
            float2 foot=seat-float2(-.145+.162*k+.125*z,.009+.038*z-.042*k);
            if(abs(foot.x)>.029) continue;
            float top=.203-.168*seat.x-(.009+.038*z-.042*k);
            float limb=soft(max(abs(foot.x)-.008-.032*abs(foot.y),abs(foot.y)-top),aa);
            c=mix(c,black+brass*.24*glint(foot.x+.008,.002),limb*(foot.y>=0.?1.:.27));
        }
        float pad=seat.y-.203+.168*seat.x;
        float box=rounded(float2(seat.x,pad),float2(.172,.039),.019);
        float3 leather=black+brass*(.24*glint(pad-.032,.004)+.027*glint(seat.x+.146,.063));
        leather+=bounce*.114*glint(pad-.021,.009)*(.73+.27*cos(seat.x*134.));
        c=mix(c,leather,soft(box,aa));
        c+=brass*.21*glint(pad-.003,.0016)*soft(abs(seat.x)-.164,aa);
        c+=brass*.36*glow(float2(seat.x-.148,pad+.019),.004);
    }
    if(x<-.009) return c;
    // The far legs, central lyre and its three gilded pedals.
    c=pianoLeg(p-float2(.078,.104),c,brass,.022,aa);
    c=pianoLeg(p-float2(.889,.093),c,brass,.025,aa);
    if(x<.55) {
        float2 b=p-float2(.211,.069);
        float h=abs(b.y);
        float fork=soft(max(abs(abs(b.x)-.025)-.008,abs(h-.197)-.152),aa);
        float brace=soft(abs(b.x-.043-.596*(h-.057))-.003,aa)*step(.056,h)*step(h,.345);
        float heel=soft(rounded(float2(b.x,h-.05),float2(.049,.017),.004),aa);
        float strength=b.y>=0.?1.:.19;
        c=mix(c,black,strength*max(max(fork,brace),heel));
        for(int i=0;i<3;i++) {
            float j=float(i)-1.;
            float u=b.x-j*.019;
            float wire=glint(u,.0018)*soft(abs(h-.208)-.141,aa);
            float pedal=soft(length(float2((u+.018)*.23,h-.026+.12*u))-.005,aa);
            c=mix(c,brass*(.66+.28*j),strength*(.29*wire+.74*pedal));
        }
    }
    c=pianoLeg(p-float2(.343,0.),c,brass,.031,aa);
    if(p.y<.292) return c;
    // Keep the instrument's outline below the vocal area, even for tall
    // columns. The lid and its prop share one angle of opening.
    float y=p.y+max(0.,p.y-.552)*.392;
    // The rim curves inwards in the treble then turns around the tail.
    float d=saturate((x-.34)/.661);
    float curve=.059*smoothstep(.08,.6,d)+.031*d*d+.038*powr(d,15.);
    float seam=.488+curve;
    float front=.354-.115*x;
    float bottom=x<.34 ? front : .315+.77*curve;
    float top=x<.34 ? .532-.129*x : seam;
    float body=soft(max(max(bottom-y,y-top),max(.005-x,x-1.)),aa);
    float3 lacquer=black+brass*(.011+.047*glint(d-.92,.14));
    lacquer+=brass*.156*glint(d-.975,.016)*smoothstep(.34,.58,y);
    lacquer+=bounce*(.093*glint(d-.337,.092)+.119*glint(x-.354,.007));
    lacquer+=brass*.23*glint(y-bottom-.007,.002);
    lacquer+=brass*.102*glint(y-top+.02,.003);
    c=mix(c,lacquer,body);
    // An open lid in three-quarter profile. Light rakes the bevel and
    // the lacquer picks up a broad, softer image of the sound board.
    float u=saturate((x-.299)/.716);
    float lip=.976-.255*u-.034*sin(5.51*u)-.133*powr(u,6.);
    float leading=.559+2.53*(x-.134);
    float hinge=.557+.033*x;
    float rim=min(leading,lip);
    float lid=soft(max(max(y-rim,hinge-y),max(x-1.015,.134-x)),aa);
    float edge=rim-y;
    float sheen=glint(.681+.103*x-y,.123);
    float3 face=black+brass*(.012+.157*sheen*(.41+.59*glint(x-.403,.304)));
    face+=bounce*(.104*glint(x+.415*y-.74,.103)+.16*glint(y-hinge,.029));
    face+=brass*(.248*glint(edge-.024,.0028)+.076*glint(edge-.031,.002));
    face*=.47+.53*smoothstep(.003,.027,edge);
    c=mix(c,face,lid);
    float bevel=glint(y-rim,.0026+aa*.23)*soft(hinge-y,aa)*soft(x-1.015,aa);
    c+=brass*bevel*(.74+.25*strain(9.*x));
    c+=brass*.095*glint(y-rim,.013)*soft(hinge-y,aa)*soft(x-1.015,aa);
    float basin=soft(max(max(y-hinge,seam-y),max(.15-x,x-.996)),aa);
    float wire=glint(fract((y-.083*x)*151.)-.5,.082);
    c=mix(c,brass*(.088+.148*wire+.215*glint(y-seam,.02)),basin);
    float prop=distanceToLine(float2(x,y),float2(.541,.532),float2(.425,.884));
    c=mix(c,black,soft(prop-.007,aa));
    c+=brass*.41*glint(prop-.006,.0025)*soft(abs(y-.693)-.165,aa);
    c+=brass*.71*glint(y-seam,.0024)*soft(.34-x,aa)*soft(x-.983,aa);
    // Ivory fronts and black keys follow the angle of the key bed.
    if(x<.525) {
        float k=x-.021;
        float keybed=y-.466+.128*k;
        float run=k-.88*max(0.,keybed);
        float keyNumber=run*(52./.296);
        float gap=fract(keyNumber);
        float keys=soft(max(abs(keybed-.009)-.027,abs(run-.148)-.148),aa);
        // Five sharps per octave. The first ivory key is A.
        int note=int(floor(keyNumber+5.))%7;
        float darkKey=(note==2 || note==6) ? 0. : 1.;
        float tooth=step(.009,keybed)*darkKey*soft(abs(gap-.5)-.279,.114);
        float3 ivory=mix(brass,float3(.917,.821,.648),.77)
            *(.32+.48*smoothstep(-.003,.005,keybed))*(.66+.34*smoothstep(.05,.28,gap));
        c=mix(c,mix(ivory,black,tooth),keys);
        float deck=y-.439+.131*k;
        c+=brass*glint(deck,.0026)*.46*soft(abs(k-.153)-.165,aa);
        // Fallboard and an empty, raised music rack.
        float2 back=float2(x-.228-.31*(keybed-.077),keybed-.077);
        float desk=rounded(back,float2(.153,.045),.008);
        c=mix(c,black+brass*.124*glint(back.y+.032,.014),soft(desk,aa));
        c+=brass*.46*glint(desk,.0025)*soft(-back.y,.003);
        float2 rest=float2(x-.253-.218*(keybed-.155),keybed-.155);
        float music=rounded(rest,float2(.098,.062),.006);
        c=mix(c,black+brass*.022,soft(music,aa));
        c+=brass*.29*glint(music,.0024);
    }
    return c;
}
// Two banks of suspended velvet behind an open, smoke-filled stage.
// Slowly varying pleat width and grazing light keep folds from tiling.
static float velvetNap(float x,float y,float t) {
    float sway=.049*sin(.33*t+8.*x+.77*y)*y*y;
    float w=x+.028*sin(8.81*x+1.6*y)+.053*y*x+sway;
    float a=83.*w+1.04*sin(w*21.5-.77*y)+.61*cos(w*42.+y);
    return .56*sin(a)+.256*cos(1.94*a+.14)+.18*sin(.54*a-.42);
}

static float3 theatreDust(float2 p,float t,float key,float scale,float3 tint) {
    float2 g=p*scale+float2(t*.093,-.142*t);
    float2 cell=floor(g);
    float r=rand2(cell+key);
    float phase=r*71.+.387*t;
    float2 centre=.221+.56*fract(float2(71.25,36.74)*r);
    float2 d=fract(g)-centre-.143*float2(cos(phase+.52*t),sin(phase*.57));
    float r2=dot(d,d);
    float radius=mix(.004,.037,powr(r,4.));
    float m=exp(-r2/(radius*radius))+.11*exp(-r2/(.0084+radius));
    return tint*m*smoothstep(.35,.98,r)*(.24+.76*strain(phase));
}

static float3 velvet(float2 uv,float t,float seed,float3 hue,float light,float pulse,
                     float answer,float reprise,float aspect,float portrait,float pixel) {
    float drift=sin(t*.107+seed*.33);
    float push=1.+.019*sin(t*.136+.61)+.005*light;
    float2 screen=(uv-float2(.5,.613))*float2(aspect,1.)/push;
    float2 pos=screen+float2(.012*drift,.613);
    float x=pos.x,y=pos.y;
    float3 gold=mix(float3(1.,.584,.279),hue,.118);
    float3 pearl=mix(float3(1.,.849,.617),hue,.084);
    float3 steel=mix(float3(.129,.257,.472),hue,.242);
    float3 wine=mix(float3(.315,.035,.059),hue*.334,.164);
    float3 room=float3(.009,.012,.029);
    float3 c=room;
    float width=aspect;
    float height=min(.318,width*.532);
    float centre=width*mix(.188,.061,portrait)+.006*drift;
    float plinth=mix(.879,.848,portrait);
    float2 piano=float2((screen.x+.004*drift-centre)/height+.398,(plinth-y)/height);
    float floorY=y-.746;
    float z=max(0.,floorY);
    float glass=noise(float2(x*161.,z*1994.))-.5;
    // Key through a theatre shutter. All slats share the same vanishing
    // point. The shutter opens on a refrain and follows the score on seeks.
    float tilt=.56-.34*portrait+.061*cos(.197*t+seed*.2);
    float shaftOrigin=centre+tilt*.77;
    float beam=x-shaftOrigin+tilt*y;
    float beamWidth=(.103+.343*y)*mix(1.,.726,portrait)*(1.+.117*reprise+.054*answer);
    float u=beam/beamWidth;
    float cones=.61+.146*sin(.185*t+5.39)+.074*pulse+.11*reprise;
    float direct=1.-smoothstep(.376,1.19,abs(u));
    float slot=.26+.53*smoothstep(-.65,.271,cos(9.*u+.104*t));
    slot+=.256*smoothstep(-.07,1.,sin(u*23.18+.216*t))+.081*cos(54.*u-.338*t);
    float shaft=direct*slot;
    float clouds=cloud(float2(2.43*x-.044*t,3.4*y+.018*t+seed));
    float mist=cloud(float2(4.77*x+.063*t,16.7*y-.041*t));
    float fog=glint(floorY+.061-.13*(mist-.5),.116);
    float violet=noise(float2(17.*x+3.*y,2.*y-.06*t));
    float iris=exp(-3.5*(x-centre)*(x-centre)-4.6*(y-.726)*(y-.726));
    float west=exp(-17.*(x+.34-.273*y)*(x+.34-.273*y));
    float accent=.912+.193*light+.047*pulse;
    float scatter=.089+.372*clouds+.076*violet;
    if(floorY<.008) {
        c+=steel*(.109+.299*west)*(.349+clouds+.23*violet);
        c+=gold*iris*(.093+.285*clouds+.34*fog);
        c+=pearl*.19*glint(floorY+.049,.087)*direct;
        // Keep a deep central opening. Velvet runs off both sides of frame.
        // The downstage edge catches the warm key but has no outlined trim.
        float side=x<0.?-1.:1.;
        float offset=side<0.?.352:.447;
        float edge=abs(x)-width*offset;
        edge+=width*(.041*cos(y*3.2+side+.35*sin(t*.23))+.027*(y-.47));
        float nap=velvetNap(x+side*.311,y,t);
        float fall=.26+.66*smoothstep(-.614,.744,nap);
        float grazed=glint(edge-.065,.154);
        float lifted=smoothstep(.056,.422,y)*(.7+.42*clouds);
        float fly=soft(-edge-.009*nap,.011);
        float3 velvetShadow=float3(.019,.007,.02);
        float3 velvetLight=wine*fall*(.321+.681*grazed)*(.217+lifted);
        velvetLight+=gold*(.214+.14*answer)*powr(saturate(nap),3.)*grazed*(.54+.46*lifted);
        float3 leg=velvetShadow+velvetLight;
        leg+=pearl*.395*glint(edge+.009*nap,.003)*fog;
        c=mix(c,leg,fly);
        float spill=glint(edge,.061)*fog*fall;
        c+=gold*(spill*.44+.141*mist*iris);
        c+=steel*.22*west*glint(y-.676,.086)*mist;
        c+=gold*(.061+.178*fog)*iris*mist;
        c+=pearl*(shaft*.66+.12*direct)*scatter*cones;
        c+=steel*glint((x+.476*width)-y*.413,.098)*.16*mist;
    }
    if(floorY>-.006) {
        // Dark French polish. Narrow seams recede towards the foot of the
        // cyclorama. The footprint and the moving shutter agree in position.
        float depth=.164/(.149+z);
        float2 plank=float2((x+.239)*depth*13.1,depth*16.4);
        float board=floor(plank.x);
        float seam=min(fract(plank.x),1.-fract(plank.x));
        float ends=fract(plank.y*.087+rand2(float2(board,79.)));
        float fibres=noise(float2(x*47.,z*833.));
        float grain=.727+.208*fibres+.081*sin(z*2317.+3.*clouds)+.23*glass;
        float varnish=grain*(.84+.16*rand2(float2(board,7.)));
        varnish*=.69+.31*smoothstep(.0,.032,seam);
        varnish*=.69+.31*smoothstep(.0,.008,ends);
        float px=x-centre+.008*glass;
        float pool=length(float2((px-.022)/(.596-.247*portrait),(z-.083)/.094));
        float ring=1.-smoothstep(.259,1.02,pool);
        float flare=glint(px,.179)*(.428+.649*fibres);
        float smear=glint(px+.102+.012*glass,.049)*glint(z-.114,.116);
        float shine=glint(px+.161,.081)+.39*glint(px-.136,.032);
        float3 deck=room+steel*(.037+.167*west*glint(z,.153));
        deck+=wine*.17*glint(x+.39*width,.117)*glint(z,.118);
        deck+=gold*(.19*direct*glint(z,.099)+.47*ring+.314*flare+.094*shine);
        deck+=pearl*(.33*ring*shaft+.233*shine)*glint(z,.18);
        deck+=gold*glint(floorY,.004)*(.052+.661*iris);
        deck+=pearl*smear*(.19+.23*fibres)*glint(z-.112,.148);
        deck+=pearl*glint(z-.041,.009)*flare*.4;
        // Shadows fan away from the hanging light and soften with distance.
        float foot=piano.y-.047;
        float shade=exp(-13.*powr(abs(foot),1.46)-3.9*(piano.x-.45)*(piano.x-.45));
        float bench=glint(piano.y-.096,.056)*glint(piano.x+.115,.173);
        float trail=soft(abs(piano.x-.332-1.81*piano.y)-.023,.016+.43*abs(piano.y))*step(piano.y,0.);
        deck*=varnish*(1.-.69*shade)*(1.-.519*bench)*(1.-.57*trail);
        c=mix(c,deck,smoothstep(-.004,.004,floorY));
    }
    float glimmer=.72+.251*light+.184*pulse+.119*reprise;
    float aa=clamp(pixel/height,.0013,.008);
    // Reflections pick up more transverse blur away from the lacquered feet.
    piano.x+=max(0.,-piano.y)*glass*.126;
    c=concertGrand(piano,c,gold,steel,aa,glimmer);
    // The key light grazes the lid, rising to a small flare at its hinge.
    float2 strike=piano-float2(.293,.856);
    c+=pearl*(.117*glow(strike,.082)+(.271+.43*pulse+.56*reprise)*glow(strike,.012))*glimmer;
    float veil=(.17+.67*direct)*(.316+.698*mist)*fog;
    c+=gold*(.141+.113*answer)*veil;
    c+=pearl*shaft*scatter*(.24+.143*direct)*cones*glint(y-.352,.504);
    float air=(.259+.23*light+.86*direct)*(1.-smoothstep(.594,.823,y));
    c+=air*theatreDust(pos,t,seed,24.,pearl);
    c+=air*.36*theatreDust(screen+.028,t*.77,seed+7.,9.4,gold);
    return c*accent;
}

// The car travels on a pair of overhead cables. Its enamel side is the
// writing surface. A second, much smaller car descends through the valley.
static float3 gondola(float2 q,float3 c,float t,float3 hue,float light,float portrait) {
    float3 iron=float3(.016,.028,.044);
    float3 brass=float3(.84,.59,.288);
    float3 enamel=mix(float3(.24,.041,.039),hue*.32,.19);
    float3 ice=float3(.676,.821,.92);
    float x=abs(q.x);
    float cable=q.y+.657+.331*q.x;
    float line=soft(abs(cable)-.004)+soft(abs(cable-.025)-.003);
    c=mix(c,iron,saturate(line));
    c+=ice*glint(cable+.005,.002)*.56;
    float bogie=soft(max(abs(cable-.013)-.015,x-.099));
    float2 wheel=float2(x-.064,cable-.018);
    float wheels=length(wheel*float2(mix(1.6,.47,portrait),1.));
    float arm=distanceToLine(q,float2(-.009,-.636),float2(.008,-.449));
    float bracket=distanceToLine(float2(x,q.y),float2(0,-.55),float2(.146,-.46));
    float support=saturate(bogie+soft(wheels-.03)+soft(arm-.017)+soft(bracket-.007));
    c=mix(c,iron,support);
    c+=brass*(glint(wheels-.014,.003)+glint(arm-.014,.003)*.43);
    float2 shell=q;
    shell.x*=1.+.141*q.y*q.y+.027*q.y;
    shell.y-=.018*q.x*q.x;
    float border=rounded(shell+float2(0,.036),float2(.497,.431),.087);
    float top=rounded(q+float2(0,.459),float2(.429,.019),.014);
    float lower=rounded(q-float2(0,.388),float2(.388,.02),.014);
    c=mix(c,iron,soft(min(top,lower)));
    c+=ice*glint(top,.003)*.69;
    if(border>.007) return c;
    float grain=noise(shell*float2(163.,14.));
    float3 body=enamel*(.78+.274*strain(q.x*6.)+.11*grain);
    body+=brass*.082*glint(shell.x+.393,.065);
    body+=ice*.034*glint(shell.x-.238,.072);
    body+=hue*.082*glint(border+.016,.021);
    float roof=shell.y+.348;
    float panes=8.-5.*portrait;
    float2 tile=float2((fract((shell.x+.5)*panes)-.5)/8.,roof+.039);
    float glass=rounded(tile,float2(.055,.046),.017);
    float frost=.28+.17*strain(tile.x*23.+t*.34)+.11*grain;
    float3 glazing=iron+ice*frost;
    glazing+=brass*(.31+.24*light)*glint(tile.y-.037,.022);
    glazing+=ice*.192*glint(tile.x+.37*tile.y+.041,.009);
    body=mix(body,iron,soft(roof-.002));
    body=mix(body,glazing,soft(glass)*soft(x-.462));
    body+=brass*glint(glass-.009,.002)*soft(x-.462)*.46;
    // A stamped ridge catches the moving light just over the lower
    // pinstripe. It remains visible when the painted line lifts away.
    float ridge=shell.y-.291+.078*exp(-abs(shell.x-.331)*27.);
    ridge+=.018*strain(shell.x*51.)*smoothstep(.168,.446,shell.x);
    body+=brass*glint(ridge,.003)*(.125+.147*light)*smoothstep(.116,.314,shell.x);
    float stripe=abs(shell.y-.323);
    body+=brass*(.57*glint(roof-.009,.003)+.61*glint(stripe-.021,.003));
    body+=brass*.26*soft(stripe-.018);
    float rivets=length(float2(fract(x*21.)-.5,(shell.y-.355)*15.));
    body+=brass*.31*soft(rivets-.056,.026);
    body=mix(body,iron,soft(abs(border+.004)-.007));
    body+=ice*.39*glint(border+.012,.002);
    return mix(c,body,soft(border));
}
static float3 alpine(float2 p,float2 q,float t,float seed,float3 hue,float light,float portrait) {
    float3 snow=float3(.689,.791,.841);
    float3 rose=mix(float3(.95,.492,.247),hue,.175);
    float3 sky=mix(float3(.101,.227,.352),rose,smoothstep(-.61,-.14,p.y));
    float clouds=cloud(p*float2(1.9,9.1)+float2(.011*t,seed));
    sky+=.22*snow*clouds;
    float2 sun=p-float2(-.638,-.416);
    sky+=rose*(.52*disk(sun,.059)+.33*glow(sun,.213));
    float3 c=peaks(p+float2(.007*t,.034),sky,float3(.092,.127,.201),seed,1.39,true);
    c=mix(c,snow,.295*smoothstep(-.19,.126,p.y));
    float d=p.y+.398-.23*p.x;
    float centre=fract(.684*p.x-.044*t+.99)-.5;
    float2 car=float2(centre,d-.074);
    float far=soft(abs(d)-.001)+rod(car,float2(0.,-.074),float2(0.,-.028),.0027);
    far+=soft(rounded(car,float2(.045,.038),.012));
    c=mix(c,float3(.038,.054,.082),saturate(far)*.91);
    c+=rose*.79*soft(rounded(car+float2(0,.009),float2(.038,.014),.005));
    for(int i=0;i<2;++i) {
        float k=float(i);
        float ground=p.y-.282+.27*abs(p.x)+.06*strain(4.*p.x+.14*t)-.057*k;
        float f=forest(float2(p.x,ground),.27*t,.051+.032*k,seed+k);
        c=mix(c,float3(.025,.069,.091)*(1.5-.793*k),max(f,soft(-ground)));
    }
    return gondola(q,c,t,hue,light,portrait);
}

// The jetty at last light. Look down the planks instead of across a fence.
// At a fixed camera height inverse depth is proportional to vertical distance
// from the horizon. The planks, piles, oil lamps and their caustics share it.
static float3 jetty(float2 uv,float t,float aspect,float seed,float light,float pulse,float portrait,
                    float3 tint,thread float &openWater) {
    const float horizon=.604;
    float walk=sin(.131*t+seed);
    float2 p=float2((uv.x-.5)*aspect,uv.y-horizon);
    float3 rose=mix(float3(.984,.479,.298),tint,.125);
    float3 gold=float3(1.,.673,.281);
    float3 mist=float3(.267,.236,.318);
    float3 dark=float3(.026,.039,.061);
    float3 sky=float3(.062,.116,.181);
    float sun=(.365+.021*portrait)*aspect;
    float h=abs(p.y);
    float2 wave=float2(0.);
    if(p.y>0.) {
        float z=1./(.105+p.y);
        float2 v=float2(p.x*z*3.,16.*z);
        float swell=noise(v+float2(-t*.34,.32*t))-.5;
        float foam=noise(v*float2(3.47,2.28)+t*.79)-.5;
        wave=float2(.64*swell+.37*foam,swell+foam*.59)*(.017+sqrt(p.y)*.159);
    }
    float2 r=float2(p.x,-h)+wave;
    float air=max(0.,-r.y);
    float3 c=mix(rose,sky,1.-exp(-5.97*air));
    float2 halo=r-float2(sun,-.064);
    float haloStrength=glow(halo,.167);
    c+=gold*.32*haloStrength;
    float cloudLine=cloud(r*float2(2.81,11.)+float2(t*.007,seed));
    float vapour=cloud(r*float2(4.3,34.)+float2(t*.021,2.3)+cloudLine*.77);
    float banks=smoothstep(.315,.764,vapour*.63+cloudLine*.37);
    c=mix(c,mix(float3(.11,.126,.214),mist,haloStrength),banks*.77);
    c+=rose*.23*glint(vapour-.531,.061)*smoothstep(.5,.561,cloudLine)*(1.-smoothstep(.06,.46,air));
    c+=gold*glow(halo,.053)*(.51-.32*banks);
    c+=float3(.954,.853,.657)*soft(length(halo)-.024,.0013)*(1.-.7*banks);
    c+=float3(.72,.687,.937)*stars(r,t*.32,12.)*.27*smoothstep(.18,.54,air);
    // The far bank has broken headlands, isolated farmhouse lights and a buoy.
    for(int i=0;i<3;i++) {
        float j=float(i);
        float x=r.x+seed+.142*j;
        float head=(.033+.081*smoothstep(.19,.89,abs(r.x)))*(.58+.72*noise(float2(6.3*x,4.+j)));
        head+=.009*noise(float2(x*42.,j))+.005*noise(float2(x*216.,j));
        head*=1.-.876*smoothstep(-.21,.63,r.x);
        float d=r.y+head-.016*j;
        float3 cliff=mix(mist,dark,.31+.25*j)*(.83+.32*noise(r*59.));
        c=mix(c,cliff+rose*.14*haloStrength,soft(-d,.0014));
    }
    float gx=r.x*117.;
    float roll=rand2(float2(floor(gx),seed));
    float2 harbour=float2((fract(gx)-.5)/117.,r.y+.003+roll*.014);
    c+=gold*step(.78,roll)*glow(harbour,.00083)*(.2+.87*roll);
    float home=.29+.061*portrait+.012*walk;
    float middle=(home-.5)*aspect;
    float side=-.438+.186*portrait;
    float span=.64-.038*portrait;
    float drift=1.+.057*walk;
    openWater=0.;
    if(p.y>0.) {
        openWater=1.;
        float z=p.y;
        float ripple=noise(float2(p.x*64.+t*.32,p.y*268.-t*.69));
        float weight=powr(max(0.,1.-p.y*1.77),.64);
        c=mix(dark,c,.46+.37*weight);
        c+=.107*float3(.34,.53,.71)*ripple;
        c+=gold*(.137+.18*light)*glint(halo.x+wave.x*.51,.03+.13*z)*(.3+.78*ripple);
        c+=gold*.68*glint(halo.x+2.*wave.x,.058)*smoothstep(.62,.88,ripple);
        // Wet wood. Each board has its own direction of grain, oil and nails.
        float x=(p.x-middle)/z-side;
        float edge=abs(x)-span;
        float far=.022*drift;
        if(z>=far && edge<.095) {
            float board=2.41*drift/z;
            float index=floor(board);
            float u=fract(board);
            float rnd=rand2(float2(index,seed));
            float twist=.051*noise(float2(x*7.,index*18.));
            float grain=noise(float2(10.7*x,47.*(u+twist)+index));
            float stain=noise(float2(x*4.8,board*.581));
            float patina=.117+.81*rnd+.39*stain+.231*grain;
            float3 timber=mix(dark,float3(.381,.203,.121),.212+.177*rnd)*patina;
            float gloss=glint(x-.46,.19)+glint(x+.46,.178);
            timber+=gold*gloss*(.057+.19*grain)*(.32+.81*stain)*(.81+.21*pulse);
            timber+=mist*(.62+.42*stain)*(.38+.51*strain(u*.71+index))*(.46-.39*z);
            float pitch=max(.024,min(.21,.00024*board/z));
            timber*=.37+.63*smoothstep(.0,pitch,min(u,1.-u));
            timber+=rose*.153*glint(u-pitch,.033);
            float nail=length(float2((abs(x)-.48)*2.83,u-.42));
            timber*=.49+.51*smoothstep(.019,.058,nail);
            timber=mix(timber,dark,.82*smoothstep(-.032,.011,edge));
            timber+=gold*.21*glint(edge+.027,.013);
            float deck=soft(edge-.017,.003/z);
            c=mix(c,timber,deck);
            openWater=1.-deck;
        }
    }
    // Receding pilings and salt-spotted lanterns. Their brightness follows
    // the lyric from the end of the jetty towards the listener.
    float lane=.5+.5*sin(.51*t+seed);
    for(int i=7;i>=0;i--) {
        float k=float(i);
        float depth=.361*drift/(1.+k*(.92+.14*k));
        if(p.y>depth*1.51 && openWater<.05) continue;
        float next=.361*drift/(1.+(k+1.)*(1.06+.14*k));
        for(int j=0;j<2;j++) {
            float sign=j==0?-1.:1.;
            float x=middle+depth*(side+sign*span);
            float top=depth*((i==0 && j==1)?.195:.10);
            bool hasLamp=(i==0 && j==1) || (i==1 && j==0) || (i==3 && j==1);
            float2 post=p-float2(x,top);
            float width=.049*depth+.001;
            float fall=glow(post,.188*depth+.001);
            float r=post.x/width;
            float dist=max(abs(post.x)-width*(1.+.023*sin(76.*post.y)),max(-post.y,p.y-depth*1.226));
            float strength=.49+.52*light+.18*pulse+.29*glint(lane-.51*k,.24);
            if(hasLamp && p.y>0. && openWater>.0) {
                float splash=glint(post.x+wave.x*.39,.01+.096*h)*smoothstep(.0,.611,p.y);
                c+=gold*openWater*splash*strength*.44*(.67+.33*strain(398.*p.y+t*1.31));
            }
            float2 a=float2(x,depth*.353);
            float2 b=float2(middle+next*(side+sign*span),next*.353);
            float v=saturate((p.y-b.y)/max(.0001,a.y-b.y));
            float rope=distanceToLine(p-float2(0.,.21*depth*sin(M_PI_F*v)),a,b);
            float cord=soft(rope-depth*.011,.0014);
            c=mix(c,dark,cord*.94);
            openWater*=(1.-cord)*(1.-soft(dist,.0014));
            float3 wood=dark+.069*noise(post*float2(781.,42.));
            wood+=float3(.291,.114,.052)*(.18+.44*glint(r-.68,.13));
            wood*=1.-.25*step(.58,strain(abs(post.y)*242.))*(1.-smoothstep(.05,.189,post.y/max(depth,.01)));
            wood+=rose*.19*glint(r-.829,.087);
            c=mix(c,wood,soft(dist,.0014));
            c+=gold*.15*glint(dist,.00089)*step(.61,r);
            if(hasLamp) {
                float2 z=float2(post.x,post.y+depth*.176);
                float2 cap=z/depth;
                float shade=rounded(cap+float2(0.,.153),float2(.104,.025),.009);
                float housing=rounded(cap,float2(.077,.156),.021);
                float pane=rounded(cap,float2(.058,.107),.012);
                float casing=soft(min(housing,shade),.0041);
                c=mix(c,dark,casing);
                openWater*=1.-casing;
                c+=gold*.54*glint(housing,.004);
                c+=gold*soft(pane,.005)*(.25+.64*glint(cap.x,.038))*strength;
                c*=1.-.66*soft(abs(cap.x+.036)-.004,.003)*soft(pane);
                c+=gold*strength*(glow(z,.038*depth)*1.52+.31*glow(z,.142*depth)+.115*fall);
                c+=gold*.12*glint(post.y,.003)*step(abs(r),1.);
            }
        }
    }
    return c;
}

} // namespace Room

// OBSERVATORY / before first light
// Screen space for the mountains and focal-plane space for the rotating sky.
// Camera motion is bounded, so a long song cannot run out of landscape.
static float obBell(float x) { return exp2(-x*x); }
static float obFeather(float d,float feather) {
    return 1.-smoothstep(-feather,feather,d);
}
static float obBlock(float2 p,float2 halfSize,float aa) {
    float2 d=abs(p)-halfSize;
    return obFeather(max(d.x,d.y),aa);
}
static float obFissure(float2 p) {
    // Offset the octaves along the strata without repeating their axis.
    float a=.52, f=0.;
    for(int i=0;i<5;++i) {
        float n=Room::noise(p);
        f+=a*(1.-abs(n*2.-1.));
        p=float2(1.91*p.x-.88*p.y,.88*p.x+1.91*p.y)+17.2;
        a*=.51;
    }
    return f;
}
static float3 obSuns(float2 sky,float field,float px,float t,float core) {
    float2 v=sky*field;
    float2 cell=floor(v);
    float a=Room::rand2(cell);
    float2 d=(fract(v)-.13-.74*float2(fract(a*91.3),fract(a*161.7)))/field;
    float bright=a*a*a*a;
    bright*=bright;
    float r=max(.52*px,(.23+.77*bright)*core);
    float u=dot(d,d)/(r*r);
    float3 white=mix(float3(.53,.748,1.),float3(1.,.781,.533),fract(a*17.8));
    float exposure=(.64+.36*cos(a*132.+t*(.37+.71*a)))*min(1.16,core/px);
    float halo=.13*exp2(-u*.109);
    return white*(exp2(-u*1.7)+halo)*(.24+1.39*bright)*exposure*smoothstep(.18,.78,a);
}
static float3 obAtlas(float2 v,float aspect,float px,float light,float pulse,float reprise) {
    // A faint transit chart, like a double exposure on a glass plate. Arcs
    // follow the common polar axis. Their light travels with the sung phrase.
    float2 a=float2(aspect,1.);
    float2 pole=a*float2(.17,-.54);
    float radius=length(v-pole);
    float3 silver=float3(.53,.738,1.);
    float focus=.44+.41*light+.35*pulse+.19*reprise;
    float3 c=0.;
    for(int i=0;i<3;++i) {
        float k=float(i);
        float d=radius-(.71+k*.037+.104*k*k);
        float local=obBell((v.x/aspect-(.177+.14*k))/.378);
        c+=silver*.12*focus*local*obBell(d/(px*.62));
    }
    // A small, offset chain of reference stars. Avoid large graphic symbols.
    const float2 points[7]={float2(.032,.31),float2(.078,.206),float2(.148,.185),
        float2(.203,.081),float2(.282,.113),float2(.364,.064),float2(.461,.106)};
    float2 last=points[0]*a;
    for(int i=0;i<7;++i) {
        float k=float(i);
        float2 site=points[i]*a;
        float2 d=v-site;
        float r=length(d);
        float arrival=obBell((k*.152-light)*3.2);
        float f=.65+.18*cos(5.2*k)+arrival*(.64+.42*pulse);
        float3 tint=mix(silver,float3(1.,.82,.53),float(i==2 || i==5));
        if(i>0) {
            float margin=Room::distanceToLine(v,last,site);
            c+=tint*(.065+.115*arrival)*focus*obBell(margin/(px*.61));
        }
        c+=tint*f*(1.22*obBell(r/max(.0014,px))+.31*obBell(r/.004)+.086*obBell(r/.016));
        c+=silver*.28*f*f*(obBell(d.x/.0006)*obBell(d.y/.009)+obBell(d.y/.0006)*obBell(d.x/.009));
        last=site;
    }
    return c;
}
static float3 obNight(float2 uv,float2 q,float t,float seed,float aspect,float light,
                      float pulse,float reprise,float3 neon,float px) {
    float2 shaft=float2(aspect,1.);
    float2 polar=shaft*float2(.17,-.54);
    float2 sky=Room::rot(uv*shaft-polar,.036*sin(.035*t)+.010*sin(seed))+polar;
    float2 v=sky/shaft;
    float air=smoothstep(.12,.758,v.y);
    float3 c=mix(float3(.023,.035,.091),float3(.116,.252,.367),air);
    float lower=obBell((v.y-.715)/.114);
    float glow=obBell((v.x-.497)/.29);
    c+=lower*(float3(.186,.137,.122)+glow*float3(.44,.207,.066));
    c+=float3(.054,.095,.068)*obBell((v.y-.583+.058*v.x)/.092)*(.48+.52*glow);
    // Dust and hydrogen clouds follow one diagonal arm; dark gas separates
    // the two concentrations of light. A quiet field is left for the type.
    float2 base=float2((v.x-.865+.31*v.y)*min(1.64,aspect+.28),v.y);
    float veil=Room::cloud(base*float2(5.,3.)+seed*.037);
    float gas=obFissure(base*float2(18.,11.)+veil*.63+float2(14.,seed*.31));
    float fine=Room::noise(base*132.+6.*gas);
    float bend=base.x+(veil-.47)*.247+.017*sin(base.y*17.)+.035*(gas-.5);
    float arm=obBell(bend/.156);
    float knots=obBell((bend+.052)/.06)+.6*obBell((bend-.047)/.049);
    float rift=obBell((bend+.008*gas)/.024);
    float cloud=arm*(.33+.97*gas*gas+.28*fine)+knots*.74;
    cloud*=.42+.92*veil+.27*fine;
    float side=obBell((v.x-.878)/.294);
    float3 silicate=mix(float3(.176,.243,.366),float3(.332,.224,.228),saturate(veil+.77*bend));
    float quiet=smoothstep(.12,.506,length(q*float2(1.,1.32)));
    float luminosity=(.56+.335*light+.13*pulse+.13*reprise)*(.35+.65*quiet);
    c+=silicate*(cloud*(.37+side*.27)*luminosity);
    c*=1.-.44*rift*(.44+.66*gas);
    c+=float3(.096,.033,.065)*obBell((bend+.079)/.088)*gas;
    float2 tsky=sky+float2(seed*.013,seed*.029);
    float3 stars=obSuns(tsky,24.,px,t,.00155);
    stars+=obSuns(tsky+4.,57.,px,t,.00096)*.79;
    stars+=obSuns(tsky-7.,145.,px,t,.00069)*(.386+.93*arm);
    c+=stars*(.163+.844*quiet)*(1.-smoothstep(.45,.7,v.y))*(.66+.48*light);
    if(v.x<.675 && v.y<.48) c+=obAtlas(sky,aspect,px,light,pulse,reprise)*smoothstep(.12,.374,length(q))*(1.-smoothstep(.532,.673,v.x))*(1.-smoothstep(.384,.479,v.y));
    // The mineral colour of the key light only grazes a small penumbra.
    float radial=length(q*float2(.82,1.28));
    c+=mix(float3(.492,.702,1.),neon,.22)*(.025+.035*light+.043*pulse)*obBell((radial-.247)/.17);
    float cirrus=Room::cloud(float2(uv.x*4.+.019*t,uv.y*42.-uv.x*2.)+seed*.211);
    c+=float3(.083,.061,.052)*smoothstep(.42,.77,cirrus)*lower;
    return c;
}

// Two oblique faces carry different cross-sections of the snowpack. Folds
// radiate into the scree and become increasingly fractured away from the crest.
static float3 obMassif(float2 uv,float3 sky,float seed,float portrait,float px,float layer) {
    float x=uv.x;
    float y=uv.y+(.52*(uv.y-.749)-.037)*portrait;
    if(y<.421+.083*layer) return sky;
    float2 g=float2(x,seed*.023+14.7*layer);
    float spine=.117-x;
    float summit=.508+max(1.26*spine,-.924*spine);
    summit=min(summit,.527+max(1.57*(.142-x),.72*(x-.142)));
    summit=min(summit,.539+max(1.05*(.081-x),1.39*(x-.081)));
    summit=min(summit,.593+max(1.01*(.255-x),.619*(x-.255)));
    summit=min(summit,.593+max(1.447*(.96-x),.92*(x-.96)));
    summit=min(summit,.629+max(.616*(.04-x),.544*(x-.04)));
    float ridge=min(summit,.714-.049*Room::noise(g*float2(18.,1.)));
    if(layer>.5) {
        // A second, shaded spur sweeps down the valley and catches rim light.
        float scree=.636+.419*x-.066*Room::noise(g*float2(13.,1.));
        ridge=min(scree,.884-.151*x+.046*Room::noise(g*float2(17.,1.)));
    }
    float jag=0.;
    float scale=15.;
    for(int i=0;i<6;++i) {
        float u=x*scale;
        float h=mix(Room::rand2(float2(floor(u),g.y+float(i))),
                    Room::rand2(float2(floor(u)+1.,g.y+float(i))),fract(u));
        jag+=(h-.5)*((i<1?.58:.935)/scale);
        scale*=2.13;
    }
    ridge+=jag;
    float depth=y-ridge;
    if(depth<(-2.*px)) return sky;
    float3 stone=float3(.047,.075,.132);
    float3 blue=float3(.237,.367,.55);
    float3 silver=float3(.616,.721,.884);
    float2 pl=float2(x,y);
    float basin=obBell((x-.515)/.234);
    float wind=Room::noise(pl*26.+seed+layer*35.);
    float stoneGrain=Room::noise(pl*245.);
    // A fractured central arete, with branching ribs on opposite aspects.
    float shoulder=.119+.332*(y-.489)-.091*abs(y-.563);
    float fault=x-shoulder+.017*(wind-.49)+.003*stoneGrain;
    float side=smoothstep(-.008,.007,fault);
    float v=min(abs(fault),abs(x-.935+.228*(y-.49))+.027)
            -(.44-.167*layer)*(y-.49)+.014*wind+.0021*stoneGrain+.089*layer;
    float2 bed=float2(v*51.,(y+.103*cos(x*4.1))*16.);
    float crack=obFissure(bed*.43);
    float rill=Room::noise(bed*2.4+.65*crack);
    float stratum=Room::noise(float2(v*148.,(y+.24*x)*233.));
    float fold=Room::noise(float2(v*39.,y*7.+.33*wind));
    float light=.72*fold+.28*side;
    float mask=.43*crack+.292*rill+.131*stoneGrain+.147*stratum;
    float snow=smoothstep(.519,.599,mask+.146*light-.83*depth);
    float3 ice=mix(blue,silver,saturate(1.08*light-.13+.059*stoneGrain));
    float3 rock=stone*(.73+.62*rill+.91*fold+.27*stratum);
    rock=mix(rock,ice,snow*.87);
    rock+=float3(.233,.157,.134)*obBell(depth/.0036)*(.29+.71*crack);
    rock*=1.-.311*Room::glint(fault,.034)*(1.-side);
    float fog=.54*basin+.277*smoothstep(.044,.192,depth);
    float3 haze=float3(.243,.284,.337)+basin*float3(.169,.059,.038);
    rock=mix(rock,haze,fog);
    if(layer>.5) {
        float thin=Room::noise(float2(x*87.,43.*y+seed));
        rock=mix(rock*.207,stone*.729,thin*.665);
        rock+=float3(.126,.086,.064)*basin*(.51+.184*thin+.212*wind);
        rock+=blue*.123*obBell(depth/.011)*snow;
    }
    return mix(sky,rock,obFeather(-depth,px*1.28));
}

// Orthographic view from the opposite ridge. The shell's normal drives
// reflections, standing seams and moving slit, including at the pole.
static float3 obStation(float2 p,float3 backdrop,float t,float light,float pulse,float aa) {
    float3 c=backdrop;
    const float3 zinc=float3(.265,.367,.464);
    const float3 sky=float3(.649,.735,.871);
    const float3 basalt=float3(.031,.047,.077);
    const float3 sodium=float3(1.,.495,.156);
    float x=p.x,y=p.y;
    if(x < -3.49 || x>1.43 || y< -1.18 || y>1.34) return c;
    float grit=Room::noise(p*float2(61.,112.));
    float lamps=.876+.087*light+.03*pulse;
    // The service tunnel disappears into the foundation. One lit door and
    // its small transom make the scale of this structure legible.
    float roof=.692+.046*(x+1.)+.17*max(-x-2.03,0.);
    float service=obFeather(max(abs(x+1.598)-.88,roof-y),aa);
    float hatch=obBlock(p-float2(-1.919,.963),float2(.055,.129),aa);
    float stepLight=obBlock(p-float2(-1.773,.83),float2(.048,.024),aa);
    float3 siding=basalt*(.86+.46*grit)+zinc*.044*Room::strain(203.*x);
    siding+=.26*zinc*obFeather(y-roof-.054,aa);
    siding+=.34*sky*obFeather(y-roof-.013,aa);
    siding+=sodium*(.89*hatch+.64*stepLight)*lamps;
    siding*=1.-.53*obBlock(p-float2(-1.943,.933),float2(.006,.104),aa);
    c=mix(c,siding,service);
    // A lean weather mast with two cross booms.
    float stick=obBlock(p-float2(-1.568,.251),float2(.008,.458),aa);
    stick+=obBlock(p-float2(-1.568,-.071),float2(.09,.005),aa);
    stick+=obBlock(p-float2(-1.568,.119),float2(.067,.007),aa);
    stick+=obFeather(Room::distanceToLine(p,float2(-1.568,.024),float2(-1.892,.655))-.0026,aa);
    c=mix(c,basalt,saturate(stick));
    c+=float3(.94,.098,.03)*Room::glow(p-float2(-1.568,-.206),.014)*.84;
    // Reinforced, slightly narrower drum. The seams turn away from the eye.
    float cylinder=sqrt(max(0.,.951-x*x));
    float foot=.089+.047*cylinder;
    float wall=obFeather(abs(x)-.949,aa)*obFeather(.028-y,aa);
    float theta=atan2(x,cylinder+.001);
    float lambert=saturate(.21-.61*x+.38*cylinder);
    float3 drum=mix(basalt*.58,zinc,.46*lambert)+.026*grit;
    drum*=1.-.33*obFeather(abs(fract(theta*5.09)-.49)-.021,.053);
    drum+=float3(.12,.186,.239)*Room::glint(x+.916,.036);
    drum*=1.-.65*obFeather(y-foot-.17,.053);
    drum*=1.-.25*smoothstep(.53,1.18,y);
    float vent=obBlock(p-float2(.529,.635),float2(.128,.088),aa);
    drum=mix(drum,basalt*.44+zinc*.18*Room::strain(y*138.),vent);
    float bay=obBlock(p-float2(-.598,.777),float2(.114,.346),aa);
    float fixture=obBlock(p-float2(-.618,.371),float2(.062,.014),aa);
    float3 maintenance=basalt*.47+zinc*.087*Room::strain(151.*y);
    maintenance+=sodium*Room::glint(x+.699,.011)*.68;
    drum=mix(drum,maintenance,bay);
    drum+=sodium*lamps*(.413*Room::glow((p-float2(-.607,.421))*float2(1.,.53),.103)+fixture);
    c=mix(c,drum,wall);
    // Steel walk around the shutter track, with a physical gap between its
    // thin guard rail and the deck. Avoid evenly illuminated window rows.
    float track=abs(x);
    float edge=.074+.066*sqrt(max(0.,1.-x*x*.78));
    float skirt=obFeather(track-1.034,aa)*obFeather(abs(y-edge+.081)-.083,aa);
    c=mix(c,basalt*.55+zinc*(.077+.157*Room::strain(y*117.)),skirt);
    float deck=obFeather(track-1.138,aa)*obFeather(abs(y-edge)-.027,aa);
    c=mix(c,mix(basalt*.28,sky*.35,obFeather(y-edge+.013,aa)),deck);
    float post=obFeather(abs(fract(asin(clamp(x*.88,-1.,1.))*5.4)-.5)-.027,.047);
    float rail=max(obFeather(abs(y-edge+.14)-.004,aa),obFeather(abs(y-edge+.073)-.0028,aa));
    rail=max(rail,post*obFeather(abs(y-edge+.079)-.067,aa));
    c=mix(c,basalt*.51+zinc*.095,rail*obFeather(track-1.114,aa));
    float2 h=p+float2(0.,.056);
    float r=length(h);
    float cap=obFeather(max(h.y,r-1.),aa);
    if(cap>0.) {
        float nz=sqrt(saturate(1.-r*r));
        float3 n=float3(h,nz);
        float bearing=atan2(h.x,nz+.0001);
        float angle=.365+.103*sin(.093*t+.2);
        float s=sin(angle),co=cos(angle);
        float slit=h.x*co+nz*s;
        float opening=.148;
        float angleOfLight=saturate(dot(n,float3(-.812,-.481,.298)));
        float3 steel=mix(basalt,zinc,.103+.952*angleOfLight);
        steel+=float3(.083,.126,.29)*nz*nz;
        steel+=sky*powr(saturate(dot(n,float3(-.486,-.579,.655))),8.)*.357;
        steel+=float3(.793,.518,.274)*powr(saturate(-h.x),4.)*.253;
        steel+=sky*.19*Room::glint(r-.985,.028);
        float segment=bearing*5.093+.5;
        float seam=fract(segment)-.5;
        float frequency=aa*5.093/max(nz,.061);
        float relief=smoothstep(.07,.23,nz)*smoothstep(-1.,-.91,h.y);
        steel*=.836+.122*Room::rand2(float2(floor(segment),61.))+.054*grit;
        steel*=1.-.391*obFeather(abs(seam)-.023,min(.21,frequency))*relief;
        steel+=sky*.133*obFeather(abs(seam-.069)-.018,min(.19,frequency))*relief;
        float band=fract(asin(clamp(-h.y,0.,1.))*3.183+.42)-.5;
        steel*=1.-.265*obFeather(abs(band)-.012,.044);
        // Slit viewed obliquely, counterweights, a matte internal bearing
        // and red work light. No instrument extends past the dome profile.
        float3 inside=float3(.009,.014,.029);
        float pier=obFeather(abs(slit-.037)-.032,aa);
        float strut=obFeather(abs(fract((h.y+slit*.77)*4.1)-.5)-.022,.04);
        inside+=zinc*(.085*pier+.17*strut);
        float2 lens=float2(slit+.016,h.y+.648);
        float dial=length(lens*float2(1.,1.21));
        inside=mix(inside,float3(.023,.058,.093)+sky*.29*Room::glint(dial-.088,.009),obFeather(dial-.104,aa));
        inside+=float3(.818,.116,.031)*Room::glow(float2(slit,h.y+.102),.067)*.73;
        float railDistance=abs(slit)-opening;
        steel=mix(steel,basalt*.47,obFeather(railDistance-.046,aa));
        steel+=sky*.463*Room::glint(railDistance-.034,.012);
        steel=mix(steel,inside,obFeather(railDistance,aa));
        c=mix(c,steel,cap);
    }
    c+=sodium*lamps*(.47*Room::glow(p-float2(-1.899,.937),.084)+
       .49*Room::glow(p-float2(-.617,.365),.047));
    return c;
}

static float3 observatory(float2 uv,float2 q,float t,float seed,float aspect,float portrait,
                         float3 neon,float light,float pulse,float reprise) {
    const float2 axis=float2(aspect,1.);
    float px=max(.00017,abs(dfdy(uv.y)));
    float camera=.011*sin(t*.061+seed*.19);
    float3 c=obNight(uv,q,t,seed,aspect,light,pulse,reprise,neon,px);
    c=obMassif(uv+float2(camera*.22,0.),c,seed,portrait,px,0.);
    c=obMassif(uv+float2(camera*.51,0.),c,seed,portrait,px,1.);
    float2 anchor=float2(mix(.813,.757,portrait)+camera,.739+.032*portrait);
    float radius=min(.106,.131*aspect);
    float2 p=(uv-anchor)*axis/radius;
    c=obStation(p,c,t,light,pulse,px/radius);
    if(uv.y>.71) {
        float ground=anchor.y+radius*1.05;
        float x=p.x;
        float edge=ground+.013*max(0.,-x-2.)+.012*max(0.,x-.84);
        float grit=Room::noise(float2(x*7.,seed));
        float rough=Room::noise(float2(x*29.,seed));
        edge+=.006*(grit-.5)+.004*(rough-.5)+.014*sin(x*1.6)*smoothstep(2.,4.,abs(x));
        float depth=uv.y-edge;
        if(depth>-.006) {
            float2 floorRay=float2(x*3.39+uv.y*18.,(uv.y-.73)*53.+x*.372);
            float rock=obFissure(floorRay*.62);
            float snow=Room::noise(floorRay*.517);
            float ridge=Room::noise(floorRay*3.6);
            float3 shale=float3(.019,.032,.071)*(.58+.58*rock);
            float dust=smoothstep(.412,.692,.69*rock+.29*ridge+.20*snow-2.97*depth);
            float3 powder=float3(.136,.189,.265)*(.38+.56*ridge+.39*grit);
            float3 slope=mix(shale,powder,dust);
            float path=x+1.96+depth*(13.+7.*sin(depth*31.));
            float lamplight=obBell((x+.682)/.352)+obBell(path/.783)*1.5;
            slope+=float3(.649,.318,.121)*lamplight*obBell(depth/.033)*(.29+.55*ridge);
            slope+=float3(.155,.238,.347)*obBell(depth/.005)*(.31+.49*grit);
            slope*=1.-.733*smoothstep(.021,.16,depth);
            c=mix(c,slope,obFeather(-depth,px*1.5));
        }
    }
    // Silver-halide grain is anchored to the emulsion, not animated noise.
    float grain=Room::rand2(floor(uv*axis/px)+11.)-.5;
    c+=grain*(.012+.023*saturate(c.b));
    return max(c,0.);
}

// BALLOON VALLEY / first ascent
// The air moves east above the low inversion. A camera tracking the nearest
// envelope makes distant flights and the pinnacles drift in separate planes.
static float bvFall(float v) { return exp2(-v*v); }
static float bvSoft(float d,float a) { return 1.-smoothstep(-a,a,d); }
static float bvRect(float2 p,float2 size,float a) {
    float2 q=abs(p)-size;
    return bvSoft(max(q.x,q.y),a);
}
static float3 bvMorning(float2 uv,float2 q,float2 sun,float aspect,float seed,float t,
                        float3 neon,float light,float pulse,float reprise,float px) {
    float2 ray=(uv-sun)*float2(aspect,1.);
    float x=uv.x, y=uv.y;
    float u=x+sin(t*.039+seed)*.014;
    float radius=length(ray);
    float fog=bvFall((x-sun.x)*2.9);
    float3 amber=float3(1.21,.694,.314);
    float3 smoke=mix(float3(.073,.172,.301),float3(.392,.461,.547),smoothstep(-.083,.507,y));
    float3 dawn=mix(float3(.734,.501,.461),float3(1.28,.857,.564),fog);
    float3 c=mix(smoke,dawn,smoothstep(.342,.686,y));
    // A thin mineral blush is visible through high ice crystals.
    float2 wind=float2(u*min(1.2,aspect+.37),y+.135*(x-.25)*(x-.25));
    float warp=Room::cloud(wind*float2(4.3,9.1)+seed*.228);
    float2 strata=wind*float2(8.9,51.1)+float2(.006*t,3.154*warp)+seed*.071;
    float streaks=Room::cloud(strata);
    float wisps=Room::noise(strata*float2(4.,2.13));
    float ink=smoothstep(.364,.718,.68*streaks+.2*wisps+.12*warp);
    float window=.193+.807*smoothstep(.112,.532,length(q*float2(1.,1.04)));
    float relief=bvFall((y-.482)/.187)*(.294+.706*fog);
    float3 cirrus=mix(float3(.116,.076,.083),float3(.426,.179,.048),relief);
    c+=(ink-.382)*cirrus*window*(.332+warp);
    c+=float3(.089,.059,.056)*bvFall((y-.33)*8.4)*warp;
    c*=1.-.213*bvFall(length(q*float2(2.26,3.04)));
    // Solar bloom is brightest between the two banks of suspended dust.
    float brightness=.90+.094*light+.048*reprise+.027*pulse;
    c+=float3(.163,.087,.037)*bvFall(radius/.454);
    c+=amber*brightness*(.54*bvFall(radius/.109)+.65*bvFall(radius/.036));
    c+=float3(1.76,1.68,1.43)*bvSoft(radius-min(.0171,.031*aspect),px*2.15);
    c+=float3(.418,.264,.116)*bvFall(ray.y/.005)*bvFall(ray.x/.195)*(.44+.56*wisps);
    c+=neon*.022*bvFall(y/.53);
    return c;
}

// The caldera is made of pale, friable tuff. A dark, harder cap protects
// some columns from the rain. Other ribs have eroded into fluted fans.
static float bvCrest(float x,float s) {
    float g=0.,k=1.,a=.53;
    for(int i=0;i<5;i++) {
        float f=x*k;
        float2 h=float2(floor(f),s+float(i));
        g+=a*mix(Room::rand2(h),Room::rand2(h+float2(1.,0.)),fract(f));
        k*=2.31; a*=.478;
    }
    return g;
}
static float3 bvTuff(float3 c,float2 point,float2 sun,float seed,float portrait,float px,int index,float t) {
    float x=point.x;
    float y=point.y+portrait*(point.y-.757)*.533;
    float k=float(index);
    if(y<.523+.027*k) return c;
    float quarry=seed*.163+17.9*k;
    float spread=mix(1.,.631,portrait);
    float2 p=float2(x*spread,y);
    float flare=bvFall((x-sun.x)/.285);
    float shoulder=abs(x-.447);
    float cut=bvCrest(p.x*(9.3+k*1.3),quarry);
    float rim=Room::noise(float2(p.x*16.3,quarry));
    float kink=bvCrest(p.x*68.,quarry);
    float ridge=.713-.072*cut-.16*shoulder*shoulder-.011*kink;
    float thin=0., plane=0., cap=0.;
    if(index==1) {
        float mesa=Room::noise(float2(p.x*6.6,quarry));
        ridge=.773-.136*shoulder-.024*mesa-.051*cut-.013*kink;
        ridge-=.033*smoothstep(.462,.673,mesa)*(.93-.292*rim);
    }
    if(index>=2) {
        float nearPlane=float(index==3);
        float broad=.838+.179*nearPlane-(.086+.079*nearPlane)*shoulder;
        broad+=.052*bvFall((x-.416)/.239);
        // A meandering divide with soft vertical fluting. An apron of loose
        // stone covers the base of each stem. Only a few retain a cap.
        float rain=Room::noise(p*float2(64.,46.)+quarry);
        float chip=Room::noise(p*float2(268.,266.)+quarry);
        float sway=Room::noise(float2(p.x*9.,quarry+3.));
        float u=(p.x+.02*rain*.24+.003*chip+.056*sway)*(34.-nearPlane*19.)+quarry;
        float ig=floor(u);
        float cone=Room::rand2(float2(ig,quarry));
        float cleft=Room::rand2(float2(ig,76.));
        float s=fract(u)-(.386+.199*cleft);
        float a=abs(s);
        float height=smoothstep(.39,.92,cone)*(.292+.74*rim);
        float peak=(.041+.085*nearPlane)*height;
        float head=.046+.072*cleft;
        float foot=1.-smoothstep(.017,.378,a);
        float tip=bvSoft(a-head,.081);
        float roof=peak*(.636*foot+.364*tip);
        float shelf=(.062*rim+.104*cut+.019*kink-.077)*(.871+.347*nearPlane);
        float strata=broad-shelf;
        ridge=strata-roof-.0093*rain-.0046*chip;
        cap=bvSoft(y-(strata-peak+.006),.003)*height;
        plane=s/head;
        thin=height*foot;
    }
    float depth=y-ridge;
    if(depth< -2.*px) return c;
    float3 mauve=float3(.249,.221,.297);
    float3 ochre=float3(.826,.464,.249);
    float3 dark=float3(.069,.073,.106);
    float3 clay=mix(mauve,ochre,.067+.353*flare);
    float3 glow=float3(1.049,.595,.265);
    float3 stone=0.;
    if(index<2) {
        float vein=Room::noise(p*float2(109.,18.)+quarry);
        stone=mix(mauve,clay,.688+.361*vein);
        stone+=glow*(.235+.414*flare+.119*cut-.151*k);
        stone+=glow*flare*.247*bvFall((y-.674)/.072);
    } else {
        float2 pos=p*float2(48.,23.)+quarry;
        float bed=Room::noise(pos*float2(1.,.8));
        float shale=Room::noise(pos*float2(2.3,4.5));
        float trace=p.x+(bed-.42)*.029+.037*depth+.0031*shale;
        float edge=Room::noise(float2(trace*111.,p.y*12.01));
        float face=Room::noise(float2(trace*397.,p.y*72.03));
        float erosion=Room::noise(float2(trace*561.,p.y*372.03));
        float light=saturate(.941*edge+.545*face-.248*shale-.287-.23*thin*plane);
        float grain=Room::noise(p*float2(413.,362.));
        float shade=smoothstep(.003,.114,depth);
        float3 blue=mix(dark,mauve,.281+.314*light);
        stone=mix(blue,ochre,.062+.831*light*light);
        stone*=.697+.427*grain+.363*erosion;
        stone*=1.-.513*shade-.21*cap;
        stone+=glow*.351*bvFall(depth/.0031)*(.19+.61*bed+.27*shale);
        stone+=glow*flare*.112*(1.-shade);
        if(index==3) {
            stone*=float3(.553,.589,.653);
        } else {
            // Flat tuff dwellings, cut directly into a ledge of rock. Most
            // are unlit at dawn. Scattered hot points suggest human scale.
            float villages=Room::noise(float2(x*17.,quarry+16.));
            float terrace=y-.854-.11*cut-.036*rim+.17*shoulder-.024*kink;
            float2 tile=float2(p.x*241.,(y+.011*cut)*133.);
            tile.x+=Room::rand2(float2(floor(tile.y),16.));
            tile.y+=.36*Room::rand2(float2(floor(tile.x),32.));
            float2 parcel=floor(tile);
            float owner=Room::rand2(parcel);
            float2 door=fract(tile)-.5+.37*float2(fract(7.63*owner)-.5,fract(11.34*owner)-.5);
            float row=smoothstep(.38,.696,villages)*bvFall(terrace/.022)*smoothstep(.019,.038,depth);
            float stucco=.193*step(.781,owner)*row;
            float window=bvRect(door,float2(.226+.146*fract(owner*8.5),.167),.068);
            stone+=mix(mauve,ochre,owner)*stucco*window;
            stone+=float3(1.361,.673,.253)*row*step(.94,owner)*Room::glow(door,.183);
        }
    }
    float2 basin=float2(6.1*p.x-.024*t,54.*y+1.36*rim+.146*cut);
    float mist=saturate(.94*Room::cloud(basin+quarry)+.22*flare);
    float3 suspended=mix(float3(.777,.581,.542),float3(1.386,.881,.496),flare);
    float veil=(.123+.96*mist)*smoothstep(-.027,.058,depth);
    veil*=index==3?.124:index==2?.62:.928;
    stone=mix(stone,suspended,veil);
    return mix(c,stone,bvSoft(-depth,px*1.32));
}
// Section of an inflated envelope. The crown is ellipsoidal, the lower
// third draws together around the throat, where a short flameproof skirt
// hides the load ring. Longitude wraps with the cloth around the cylinder.
static float3 bvAerostat(float3 c,float2 p,float aa,float t,float key,float haze,float spin,
                         int livery,float pulse,float light,float reprise) {
    if(abs(p.x)>1.2+aa || p.y< -1.25-aa || p.y>2.053+aa) return c;
    float tall=.865+.219*fract(13.7*key);
    float y=p.y/tall;
    float x=p.x;
    float v=clamp(y/1.297,0.,1.);
    float throat=1.+v*v*(.737*v-1.626);
    float crown=.947+.087*fract(key*5.39);
    float rad=y<0.?sqrt(saturate(1.-y*y/(crown*crown))):throat;
    float dr=y<0.? -y/max(.01,rad*crown*crown) : v*(2.211*v-3.252)*.771;
    float xn=clamp(x/max(.001,rad),-1.,1.);
    float depth=sqrt(saturate(1.-xn*xn));
    float longitude=atan2(xn,.0001+depth);
    float gores=(livery==0?24.:livery==1?16.:20.)*.15915494;
    float sector=gores*longitude+spin;
    float panel=floor(sector);
    float across=fract(sector)-.5;
    float scallop=across*across;
    float cover=y<0.?length(float2(x,y/crown))-1.:(abs(x)-rad)*rsqrt(1.+dr*dr);
    cover+=scallop*.046*smoothstep(-1.01,-.967,y)*(1.-smoothstep(.81,1.31,y));
    float shape=bvSoft(max(cover,y-1.297),aa);
    float3 result=c;
    float3 vapor=mix(float3(.647,.468,.465),float3(.972,.596,.324),saturate(.8*c.r-.22*c.b));
    float surge=sin((.78+.158*key)*t+9.7*key);
    float torch=smoothstep(.67,.989,surge);
    float burner=(.199+1.069*torch+.085*reprise)*(.964+.064*sin(t*18.7)+.081*pulse+.027*light);
    float3 fire=float3(1.49,.437,.092);
    float3 edgeLight=float3(1.153,.599,.214);
    float3 ink=float3(.054,.037,.053);
    if(shape>0.) {
        float dyeLot=Room::rand2(float2(panel,key));
        float cloth=Room::noise(float2(across*11.,y*46.));
        float fold=Room::noise(float2(.279*across+sector*17.,y*17.));
        float theta=longitude+across*.367;
        float3 n=normalize(float3(sin(theta),-dr/tall,cos(theta)));
        float lower=smoothstep(.17,1.31,y);
        float azimuth=saturate(-.865*n.x+.342*n.y-.289*n.z);
        float fresnel=powr(saturate(1.-n.z),3.4);
        float bounce=saturate(-n.y+.239*n.z);
        // Reinforcing tapes follow the load path, thin rolled hems travel
        // around each latitude. Only resolve the small seams when near.
        float parallel=(y+.126*rad*depth+.023*across*across)*7.69;
        float f=fract(parallel)-.5;
        float distant=smoothstep(.005,.034,aa);
        float linen=.803+.123*dyeLot+.076*cloth+.151*fold;
        float lift=saturate(.204+.78*azimuth+.315*bounce);
        float3 cream=float3(1.059,.852,.647);
        float3 paprika=float3(.822,.178,.046);
        float3 saffron=float3(.962,.429,.087);
        float3 claret=float3(.463,.059,.051);
        float3 indigo=float3(.079,.134,.197);
        float3 sail=paprika;
        if(livery==0) {
            float band=fract((panel+24.)/6.);
            float inset=step(.164,band)*step(band,.52);
            sail=mix(claret,paprika,step(.142,band));
            sail=mix(sail,saffron,inset*.893);
            float needle=y+.231*rad*depth;
            float taper=abs(needle+.019)-(.197+.71*inset);
            float accent=step(.66,band)*bvSoft(taper,.017);
            sail=mix(sail,cream,accent*.891);
            sail=mix(sail,claret,.84*smoothstep(.827,.869,needle));
            sail=mix(sail,cream,bvSoft(abs(needle-.794)-.012,.012)*.683);
            sail=mix(sail,claret,.73*bvSoft(needle+.823,.024));
        } else if(livery==1) {
            float check=step(.48,fract((panel+floor((y+depth*.087)*3.2)+64.)*.25));
            sail=mix(indigo,float3(.079,.369,.35),dyeLot);
            sail=mix(sail,cream,check*.904*bvSoft(abs(y+depth*.117)-.527,.013));
        } else if(livery==2) {
            sail=mix(cream,saffron,.73*dyeLot);
            sail=mix(sail,indigo,.92*bvSoft(abs(y+.116*depth-.207)-.179,.028));
        } else {
            sail=mix(claret,indigo,dyeLot*.879);
            sail=mix(sail,paprika,.65*bvSoft(abs(y+depth*.116+.37)-.24,.029));
        }
        sail*=linen*(1.-.51*scallop);
        float seam=bvSoft(.483-abs(across),min(.147,.019+.2*aa*gores));
        float hem=bvSoft(abs(f)-.019,.048);
        float3 fabric=sail*(float3(.946,.772,.673)*lift);
        fabric+=float3(.067,.079,.132)*(.381+.834*bounce);
        fabric+=sail*fire*(.369*azimuth+.169)*(.913-.459*bounce);
        float hot=bvFall((x+.011)/(.192+.52*rad))*bvFall((y-1.016)/.565);
        fabric+=burner*fire*(.61*sail+.307)*hot;
        fabric*=1.-(.34*seam+.196*hem)*(1.-distant);
        fabric+=edgeLight*(.629*fresnel*azimuth+.051*seam*(1.-distant));
        fabric*=1.-lower*.227;
        fabric+=edgeLight*.257*bvFall(cover/.018)*saturate(-n.x);
        fabric=mix(fabric,vapor,haze*.817);
        result=mix(result,fabric,shape);
    }
    if(y>1.147) {
        float skirt=bvRect(float2(x,y-1.322),float2(.108+.09*(y-1.3),.072),aa);
        float frame=bvRect(float2(x,y-1.493),float2(.099,.014),aa);
        float basket=bvRect(float2(x,y-1.657),float2(.101-.142*(y-1.657),.077),aa);
        float top=bvRect(float2(x,y-1.576),float2(.122,.015),aa);
        float rope=bvSoft(Room::distanceToLine(float2(abs(x),y),float2(.182,1.209),float2(.073,1.561))-.006,aa);
        float upright=bvSoft(Room::distanceToLine(float2(abs(x),y),float2(.067,1.474),float2(.09,1.609))-.009,aa);
        ink=mix(ink,vapor,haze*.801);
        float3 wicker=ink+float3(.126,.044,.01)*(.76+.24*Room::strain(167.*y));
        wicker+=edgeLight*.335*bvFall((x+.093)/.012);
        result=mix(result,wicker,basket);
        result=mix(result,ink,saturate(frame+rope+skirt+top+upright));
        float2 source=float2(x+.005*sin(t*13.),y-1.438);
        float flame=bvFall(source.x/.021)*bvFall(source.y/.059);
        result+=burner*(fire*(.72*Room::glow(source,.047)+.14*Room::glow(source,.21))+
                float3(1.72,1.29,.74)*flame);
    }
    return mix(result,c,.183*haze);
}

// Small specks of traffic in the gold band above the caldera, then a pair
// of middle-distance craft and a single balloon close enough to see rigging.
static float3 bvFlight(float3 c,float2 uv,float t,float seed,float portrait,float aspect,
                       float px,float light,float pulse,float reprise) {
    float2 axis=float2(aspect,1.);
    float move=.012*sin(t*.053+seed*.83);
    const float4 fleet[10]={
       float4(.083,.483,.022,3.),float4(.376,.624,.010,0.),
       float4(.292,.579,.007,1.),float4(.423,.691,.007,2.),
       float4(.537,.662,.014,3.),float4(.952,.565,.01,0.),
       float4(.154,.583,.024,2.),float4(.667,.649,.027,0.),
       float4(.732,.543,.041,1.),float4(.847,.317,.149,0.)};
    const float2 narrow[10]={
       float2(.084,.552),float2(.409,.648),float2(.246,.581),float2(.482,.709),
       float2(.521,.627),float2(.953,.633),float2(.119,.658),float2(.824,.586),
       float2(.316,.122),float2(.815,.15)};
    for(int i=0;i<10;++i) {
        float k=float(i);
        float4 location=fleet[i];
        float2 anchor=mix(location.xy,narrow[i],portrait);
        float phase=seed*.23+2.84*k;
        float r=location.z;
        float distance=i==9?1.:i==8?.615:.302;
        r=min(r,aspect*(i==9?.118:i==8?.055:r*1.32));
        // At intermediate window widths the dominant envelope travels
        // around the right side of the lettering. The second balloon
        // recedes into the distance and returns above the text on a phone.
        if(i==9) {
            float bridge=sin(3.14159265*portrait);
            anchor.x+=.096*bridge;
            anchor.y-=.064*bridge;
            r*=1.-.424*bridge;
        } else if(i==8) {
            float reach=smoothstep(.0,.216,portrait);
            float emerge=smoothstep(.636,.931,portrait);
            anchor=portrait<.436 ? location.xy+float2(.046,.024)*reach:narrow[i];
            r*=1.-reach+emerge;
            if(r<px) continue;
        }
        float delta=sin(.13*t+phase);
        anchor.x+=(.012+.007*distance)*sin(.051*t+phase)+move;
        anchor.y+=(.017+.008*distance)*sin(.092*t+phase+.41);
        anchor.x=min(anchor.x,.983-r/aspect);
        float2 d=(uv-anchor)*axis;
        if(abs(d.x)>1.51*r+px || d.y< -1.32*r-px || d.y>2.14*r+px) continue;
        float2 p=Room::rot(d/r,.019*delta);
        float fog=i==9?.005:i==8?.257:i==7?.494:.35+.264*fract(2.63*k);
        float rotation=.573+1.4*sin(.043*t+phase);
        c=bvAerostat(c,p,px/r,t,1.266+.513*k,fog,rotation,int(location.w),pulse,light,reprise);
    }
    return c;
}

static float3 balloonValley(float2 uv,float2 q,float t,float seed,float aspect,float portrait,
                          float3 neon,float light,float pulse,float reprise) {
    float px=max(.00017,abs(dfdy(uv.y)));
    float2 sun=float2(.238+.023*sin(seed*.77),.641+.034*portrait);
    float3 c=bvMorning(uv,q,sun,aspect,seed,t,neon,light,pulse,reprise,px);
    float pan=.017*sin(t*.053+seed*.83);
    for(int layer=0;layer<4;layer++) {
        float2 place=uv-float2(pan*(.031+.089*float(layer*layer)),0.);
        c=bvTuff(c,place,sun,seed,portrait,px,layer,t);
    }
    c=bvFlight(c,uv,t,seed,portrait,aspect,px,light,pulse,reprise);
    float grain=Room::rand2(floor(uv*float2(aspect,1.)/px)+17.)-.5;
    c+=grain*(.012+.021*saturate(c.g));
    return max(c,0.);
}


// The three valleys have different horizons, snow lines and sources of light.
// A reflected ray traces the very same ridge as one above the lake.
static float3 alpineTown(float2 p, float3 c, float t, float seed, float light, float pulse) {
    using namespace Room;
    float3 ember=float3(1.,.514,.176), indigo=float3(.017,.034,.071);
    float3 snow=float3(.371,.493,.677);
    if(p.y<-.255) return c;
    float sweep=.33+.64*strain(t*.272+seed);
    for(int row=0;row<3;row++) {
        float r=float(row);
        float ridge=.039+.088*r+.042*sin(p.x*3.4+r*2.57)-.105*abs(p.x);
        float y=p.y-ridge;
        float width=.074+.068*r;
        float lot=p.x/width+.127*seed+r*12.46;
        float k=floor(lot);
        float n=rand2(float2(k,seed+r));
        float q=rand2(float2(k+r*7.,seed+13.));
        float block=rand2(float2(floor(k*.38),r+seed*1.3));
        float x=fract(lot)-.5+.253*(n-.5);
        float floorLine=y/width+.042*n;
        float haze=.23*(2.-r);
        float under=soft(-y,.0016);
        float shade=noise(float2(p.x*6.+r,p.y*38.+seed));
        float3 powder=mix(indigo,snow,.446+.193*shade-.203*r/2.);
        powder*=.69+.15*glint(y,.023)+.128*noise(p*float2(22.,247.));
        // Tall, narrow lodges alternate with broad houses tucked into the snow.
        float eave=.145+.141*block;
        float pitch=.45+.732*n;
        float peak=.21+eave*pitch+.186*q;
        float apex=.077*(q-.5);
        float roof=floorLine+peak-abs(x-apex)*pitch;
        float side=soft(abs(x)-eave,.009);
        float chalet=side*soft(-roof,.008)*soft(floorLine-.017,.011);
        float paneX=abs(x)-eave*.515;
        float paneY=floorLine+.13;
        if(q>.59) paneY=min(abs(paneY),abs(paneY+.161));
        float window=soft(rounded(float2(paneX,paneY),float2(.023+.025*n,.049),.004),.006)*soft(.008-abs(paneX),.004);
        float glimmer=(.54+.4*q+.23*light+.096*pulse)*smoothstep(.08,.45,n);
        float3 logs=indigo*(1.78-.91*side+.65*strain(floorLine*68.));
        logs+=float3(.17,.076,.043)*glint(x+eave,.145);
        logs+=ember*glimmer*(window*.94+glow(float2(x,floorLine+.107),.103)*.272);
        float chimney=soft(max(abs(x-eave*.61)-.025,abs(floorLine+peak-.083)-.152),.009)*step(.34,n);
        float gable=soft(abs(x)-eave-.043,.009)*soft(abs(roof)-.033,.009);
        float3 roofSnow=snow*(.92+.47*step(apex,x)+.22*q);
        float base=forest(float2(p.x+.049*r,y+.014),seed+r,width*.285,seed+17.*r);
        c=mix(c,mix(indigo,snow,.063+.56*haze),base);
        if(n+.48*block>.69 && (row!=2 || q<.26)) {
            float outgas=glint(x-eave*.61+.064*sin(floorLine*9.+t*.65),.087)
                *glint(floorLine+peak+.12,.164)*smoothstep(.045,.13,-floorLine-peak);
            c+=powder*.37*outgas;
            c=mix(c,indigo,chimney);
            c=mix(c,logs,chalet);
            c=mix(c,roofSnow,gable);
            c+=ember*.19*glimmer*glow(float2(x,floorLine+.156),.23);
            powder+=ember*.39*glimmer*glow(float2(x,floorLine),.273);
        }
        c=mix(c,powder,under);
        if(row==0) {
            // A single copper spire, with a lit belfry on the shaded slope.
            float2 d=p-float2(.364,-.007);
            float wall=soft(max(abs(d.x)-.026,abs(d.y)-.072));
            float copper=soft(max(abs(d.x)-.039-.291*(d.y+.07),d.y+.07));
            c=mix(c,indigo*.83,max(wall,copper));
            c+=snow*.79*glint(d.x+.037+.291*(d.y+.07),.002)*copper;
            c+=ember*(.84+.28*sweep)*glow(d+float2(0.,.034),.009);
            c+=ember*.74*soft(rounded(float2(abs(d.x)-.011,d.y+.037),float2(.004,.013),.003));
        }
    }
    return c;
}

static float3 mountainPass(float2 uv,float2 sky,float2 q,float t,float seed,int id,
                           float aspect,float portrait,float light,float pulse,float px,float3 dye) {
    using namespace Room;
    if(id==41) {
        // Mist in a steep river gorge. The paired lights cross above the inlet,
        // with a reflected thread of gold breaking apart towards the viewer.
        float x=sky.x/max(.92,aspect);
        float y=uv.y;
        float3 dusk=mix(float3(.034,.078,.148),float3(.92,.419,.279),smoothstep(.09,.924,y));
        float vapour=cloud(float2(x*4.+.034*t,y*11.81+seed));
        float3 c=dusk+float3(.212,.233,.267)*vapour;
        float3 gold=float3(.979,.492,.166);
        const float shore=.827;
        if(y>shore) {
            float scatter=noise(float2(x*69.,y*439.-1.15*t));
            float stream=x+.077*(scatter-.5);
            c=float3(.026,.071,.116)+dusk*.419*scatter*exp(-6.5*(y-shore));
            c+=gold*glint(stream+.125,.065)*scatter*.69;
            c+=gold*glint(abs(stream)-.378,.036)*scatter*.31;
        }
        for(int j=0;j<4;j++) {
            float k=float(j);
            float flank=(j%2==0?-x:x);
            float cut=.142*k+.203*noise(float2(7.1*x,k+seed));
            float edge=shore-.21+.105*k-.45*flank+.067*cut;
            edge+=.036*noise(float2(23.*x,k))+.009*noise(float2(144.*x,k));
            float bottom=shore+.048*k;
            float bed=bottom-max(0.,y);
            float bank=soft(max(edge-y,-bed),.002);
            float waterEdge=soft(max(edge-bottom-1.53*bed,bed),.003);
            float3 bluff=mix(float3(.276,.244,.324),float3(.014,.019,.034),k*.32);
            float mist=glint(y-bottom+.026*cut,.116)*(.62+vapour);
            c=mix(c,bluff+mist*float3(.166,.147,.199)*(1.-.271*k),bank);
            c=mix(c,bluff*.68,waterEdge*.58);
        }
        return suspension(q,c,t,pulse);
    }
    bool lake=id==38, village=id==40, snow=id==36;
    float2 r=float2(sky.x/max(.92,aspect)+.5,sky.y+(lake?.62:.692));
    float3 upper=lake?float3(.043,.154,.236):village?float3(.019,.021,.091):float3(.091,.127,.21);
    float3 fog=lake?float3(.672,.924,.885):village?float3(.686,.36,.307):float3(.883,.682,.729);
    fog=mix(fog,dye,.131);
    float3 skyColor=mix(upper,fog,smoothstep(.051,.796,r.y)*smoothstep(-.23,.72,r.y));
    float cloudCover=cloud(float2(r.x*3.7+t*.019,r.y*9.+seed));
    skyColor+=fog*(.21+.064*light)*smoothstep(.334,.779,cloudCover);
    skyColor+=stars(sky,t,seed)*.247*(1.-smoothstep(.21,.649,r.y));
    if(village) {
        float2 moon=(r-float2(.793,.211))*float2(aspect,1.);
        skyColor+=float3(1.,.825,.595)*(.847*disk(moon,.027)+.353*glow(moon,.071));
    }
    if(lake) {
        float2 band=float2(r.x*4.+t*.016,seed+.62*r.y);
        float flow=.174+.154*noise(band)+.071*sin(band.x*2.+t*.142);
        float curtain=glint(r.y-flow,.133)*(.49+.51*noise(float2(band.x*31.+t*.064,seed)));
        skyColor+=float3(.037,.287,.185)*curtain*(.536+.396*light);
    }
    float2 terrain=r;
    if(lake) terrain=float2(1.042-r.x*.974,r.y*1.229+.005);
    if(village) terrain=float2(.825*r.x+.121,r.y*.925+.094);
    if(snow) terrain=float2(r.x*1.112-.061,r.y*.817+.055);
    float3 c=obMassif(terrain,skyColor,seed,portrait*.533,px,0.);
    c=obMassif(terrain-float2(0.,.027),c,seed,portrait*.45,px,1.);
    float veil=noise(float2(r.x*7.+t*.037,seed+r.y*15.));
    float bank=glint(sky.y+.006+.056*(veil-.5),lake?.032:.069);
    if(lake) {
        c=mix(c,c*float3(.61,1.02,1.053),smoothstep(.28,.6,r.y));
        float2 ground=float2(sky.x,sky.y-.021+.035*sin(4.*sky.x)-.061*glint(r.x-.53,.157));
        float f=forest(ground,t*.004,.019,seed+7.);
        c=mix(c,float3(.022,.074,.096),max(f,soft(-ground.y)));
        return mix(c,fog,.31*bank);
    }
    c=mix(c,fog,.37*bank);
    for(int i=0;i<3;++i) {
        float k=float(i);
        float slope=.036+.063*k+.065*sin(sky.x*3.7+k*2.+.8);
        float copse=noise(float2(6.3*sky.x+seed,k*4.7));
        if(snow) slope+=.039+.051*glint(sky.x,.417)+.081*(copse-.5)+.066*cos(3.*sky.x+k*1.34);
        float2 ground=float2(sky.x,sky.y-slope);
        float width=snow ? .018+k*.027 : .027+k*.021;
        float shift=(.067+.109*k)*sin(.102*t)+.91*k;
        float2 drift=ground+float2(.009*cos(ground.x*27.+k)+.062*k,.033*noise(float2(ground.x*13.,k)));
        float f=forest(drift,shift,width,seed+k);
        float second=forest(drift+float2(.062,-.011),shift*.67,width*.725,seed+13.+k);
        float down=forest(drift-float2(.002,.008),shift,width,seed+k);
        c=mix(c,float3(.119,.162,.219)*(1.-.29*k),second*(snow?smoothstep(.19,.48,copse):1.));
        float3 pine=mix(float3(.087,.126,.202),float3(.008,.029,.041),k*.48);
        float3 dust=pine+fog*.35*max(0.,f-down);
        if(snow) {
            // Snowfields break the treeline. The last slope holds violet light.
            float clearing=smoothstep(.39,.58,copse);
            float3 snowTint=mix(float3(.114,.137,.213),fog*.78,glint(ground.y,.049)*.68);
            snowTint*=.86+.16*noise(float2(sky.x*16.,ground.y*163.));
            c=mix(c,snowTint,soft(-ground.y));
            float bent=forest(drift+float2(.029*k,.043*(clearing-.5)),shift,width,seed+k+61.);
            c=mix(c,dust,bent*clearing);
        } else c=mix(c,dust,max(f,soft(-ground.y)));
        if(k<2.) c=mix(c,fog,(.249-.071*k)*glint(ground.y,.151+.076*veil));
    }
    if(village) c=alpineTown(sky,c,t,seed,light,pulse);
    if(snow || village) {
        for(int i=0;i<2;i++) {
            float k=float(i);
            float2 plane=sky*float2(31.-16.*k,17.-9.*k);
            plane.x+=.42*sin(t*.51+k+sky.y*4.)+t*(.21+k*.163);
            plane.y-=t*(1.34+.55*k);
            float n=rand2(floor(plane)+seed);
            float2 flake=fract(plane)-.5+float2(.41*sin(n*13.),.24*cos(21.*n));
            c+=float3(.76,.829,.921)*glow(flake,.027+.013*k)*step(.73,n)*(.49+.32*k);
        }
    }
    return c;
}

// The lit scene, local ink colour and projected UVs are smooth at the scale
// of a stroke. Only the final glyph sample needs the full panel resolution.
struct LitStage { float3 room; float3 ink; float2 page; };

// The final five locations have their own optical systems. They share no
// camera or geometry changes with the original sixty projections.
namespace Lantern {
using namespace Room;

static float3 projector(float2 uv, float2 p, float t, float pulse) {
    float3 amber=float3(1.,.52,.21);
    float gate=1.-smoothstep(.385,.391,abs(p.y+.018)+.046*p.x*p.x);
    float y=p.y+.018+.022*p.x*p.x;
    float lamp=glow(p-float2(.32,-.24),.34);
    float f=.24+.18*noise(p*1.9+float2(.036*t,0))+.039*pulse;
    float3 c=float3(.04,.018,.026)+gate*(f*float3(.78,.33,.14)+.24*lamp*amber);
    // Silvered screen, illuminated from a moving booth behind the viewer.
    float2 beam=p-float2(-.46+.021*sin(t*.31),-.53);
    float ray=beam.x/max(.01,beam.y);
    c+=amber*(.25+.043*noise(float2(ray*85.,t*.28)))*exp(-abs(ray-.94)*1.9)
        *saturate(1.-beam.y)*smoothstep(0.,.038,beam.y);
    float d=abs(y);
    float sprocket=box(float2(fract(uv.x*22.-t*.43)-.5,(d-.439)*14.),float2(.246,.17));
    c+=amber*(.39*sprocket+.25*exp(-390.*abs(d-.40))+.06*lamp);
    c+=float3(1.,.53,.22)*(.24*stars(p+float2(t*.011,.044*t),32.,21.)+.12*lamp);
    c+=float3(.96,.17,.019)*(.58+.32*cos(t*.57))*exp(-19.*uv.x);
    return c;
}

static float3 chapel(float2 p, float t) {
    float3 blue=float3(.16,.31,.95), gold=float3(1.,.59,.22);
    float2 q=p-float2(0.,-.222);
    float r=length(q), a=atan2(q.y,q.x);
    float rosette=abs(cos(8.*a));
    float tracery=abs(fract(r*21.+.16*rosette)-.5);
    float3 glass=mix(blue,float3(.91,.19,.37),.5+.5*cos(12.*a+31.*r));
    float3 c=float3(.026,.037,.095)+blue*glow(q,.29)*.26;
    c+=disk(q,.19)*glass*(.94-.57*smoothstep(.3,.43,tracery))*(.24+.65*rosette);
    c+=gold*(.64*exp(-620.*abs(r-.189))+.97*glow(q,.036));
    float x=abs(p.x);
    for(int i=0;i<4;i++){
        float z=1.+float(i)*.57;
        float2 wall=float2(x,.15-p.y)/z;
        float D=length(float2(wall.x+.19,max(0.,wall.y-.32)))-.532;
        float rib=abs(D);
        c*=1.-.75*(1.-smoothstep(.012,.025,rib));
        c+=gold*.59*exp(-490.*abs(D+.014));
        c+=blue*.35*exp(-190.*abs(D-.022));
    }
    float shafts=noise(float2(59.*(p.x+.46*p.y),.1*t));
    c+=mix(blue,gold,.42+.22*sin(17.*p.x))*(.06+.19*shafts)*saturate(.8-p.y);
    return c;
}

static float3 orchard(float2 p, float t, float seed) {
    float2 q=p-float2(-.235,.026);
    float3 sun=float3(1.,.52,.175);
    float3 c=mix(float3(.15,.25,.34),float3(.97,.52,.24),smoothstep(-.6,.14,p.y));
    c+=sun*(glow(q,.24)*.48+disk(q,.062));
    c+=float3(.27,.18,.13)*cloud(p*float2(2.1,6.)+float2(t*.009,seed));
    for(int i=0;i<4;i++){
        float z=float(i);
        float x=p.x+.007*t*(.2+z);
        float ridge=.078+.069*z+.034*cos(7.*x+z*3.)+.026*noise(float2(13.*x,z));
        float3 field=mix(float3(.6,.38,.21),float3(.037,.105,.079),z*.314);
        c=mix(c,field,smoothstep(ridge-.002,ridge+.002,p.y));
        float n=14.-3.1*z;
        float index=floor(x*n);
        float key=rand2(float2(index,z)+seed);
        float2 tree=float2(fract(x*n)-.5,(p.y-ridge)*n);
        tree.x+=.07*sin(t*.81+key*23.)*min(.85,abs(tree.y));
        float3 pine=field*float3(.49,.71,.63);
        float foliage=length(tree*float2(.86,1.)+float2(0.,.45))-.21-.095*key
                      -.13*noise(tree*11.+key);
        float limb=box(tree+float2(0.,.2),float2(.026,.27));
        c=mix(c,pine,max(limb,1.-smoothstep(-.018,.012,foliage)));
        c+=sun*.22*exp(-abs(foliage)*25.)*saturate(-tree.y);
    }
    float2 mote=p*6.+float2(-.24*t,.21*t);
    float id=rand2(floor(mote));
    c+=sun*(.61*disk(rot(fract(mote)-.5,t+id*41.)*float2(.77,2.),.034)*step(.77,id));
    return c*(1.-.51*glow(p,.45));
}

static float3 express(float2 p, float t, float seed) {
    float3 cyan=float3(.13,.77,1.),red=float3(1.,.096,.054);
    float3 c=float3(.033,.047,.097)+.43*float3(.29,.2,.43)*glow(p,.33);
    float side=step(0.,p.x);
    float3 light=mix(cyan,red,side);
    float x=abs(p.x), y=p.y-.136;
    float b=.035+.239*rand2(float2(floor(p.x*27.),seed));
    float w=rand2(floor(float2(p.x*144.,p.y*99.)));
    if(y<0. && -y<b && x>.168){
        c*=.38;
        c+=light*step(.87,w)*.59*box(fract(p*float2(144.,99.))-.5,float2(.33,.19));
    }
    if(y>0.){
        float depth=.047/(y+.003);
        float lane=(p.x-.036*cos(t*.24+depth)) / (y+.003);
        float d=abs(lane);
        c=float3(.024,.025,.053)+.024*noise(float2(95.*lane,depth*19.));
        c+=light*(.29+.21*noise(float2(185.*lane,depth*51.+t)))*exp(-2.*abs(d-1.47));
        c+=float3(.61,.63,.68)*step(.58,fract(depth*3.-t*1.1))*exp(-68.*abs(d-1.05));
        c+=light*(exp(-35.*abs(d-2.31))+.68*exp(-26.*abs(d-1.62)));
        c+=light*exp(-28.*abs(d-1.82))*smoothstep(.14,.42,fract(depth*1.8-t*.37));
    }
    for(int i=0;i<6;i++){
        float z=fract(float(i)/6.+t*.081);
        float k=.037+z*z*.98;
        float2 base=float2(1.4*k,.49*k);
        float2 top=base-float2(0.,1.17*k);
        float2 head=top-float2(.286*k,.053*k);
        float2 v=float2(x,y);
        c*=1.-.86*rod(v,base,top,k*.014);
        c+=light*(rod(v,top,head,k*.018)+glow(v-head,.079*k))*smoothstep(.04,.32,z);
    }
    return c+float3(.77,.61,.79)*glow(float2(p.x,y),.083);
}

static float3 display(float2 p, float t, float seed, float pulse) {
    float3 c=float3(.036,.021,.104)+float3(.21,.056,.17)*smoothstep(-.14,.276,p.y);
    for(int i=0;i<4;i++){
        float stamp=t*.217+float(i)*.25;
        float k=fract(stamp);
        float a=rand2(float2(floor(stamp)+seed,float(i)));
        float2 center=float2((float(i%2)*2.-1.)*(.15+.43*a),-.23+.25*a);
        float2 q=p-center;
        q.y-=.27*k*k;
        float r=length(q), angle=atan2(q.y,q.x);
        float ray=angle*12.7324;
        float brightness=rand2(float2(floor(ray),a));
        float len=(.17+.17*brightness)*(1.-exp(-5.*k));
        float particle=exp(-abs(r-len)*297.);
        float trail=exp(-abs(r-len)*23.)*step(r,len);
        float spoke=exp(-abs(fract(ray)-.5)*13.);
        float3 tint=mix(float3(1.,.19,.21),float3(1.,.74,.27),a);
        if(i==2)tint=float3(.21,.76,.94);
        c+=tint*(1.-smoothstep(.29,.96,k))*(spoke*(2.7*particle+trail)+
            glow(q,.028)*exp(-k*11.)+glow(q,.22)*.11)*(1.+pulse*.22);
    }
    float roof=.29-.09*rand2(float2(floor(p.x*41.),seed));
    if(p.y>roof)c=float3(.018,.013,.047)+step(.89,rand2(floor(p*float2(146.,194.))))*
        float3(.36,.21,.093);
    return c;
}

static LitStage light(Room::Frame v, constant Room::Scene& s, texture2d<half> writing,
                      texture2d<half> haze, int id) {
    float2 uv=v.uv;
    float aspect=max(.85,s.screen.x/s.screen.y);
    float t=s.clock.x, seed=s.clock.z, pulse=saturate(s.cue.x);
    float2 p=(uv-.5)*float2(aspect,1.);
    float2 page=uv;
    float3 c;
    float3 ink=float3(1.);
    float edge=id==61?.247:.282;
    bool reflection=(id==61 || id==64) && p.y>edge;
    float2 q=p;
    if(reflection){
        q.y=edge-(p.y-edge)*2.56;
        q.x+=.058*(noise(float2(p.x*23.,p.y*342.-t*1.52))-.5);
    }
    switch(id){
        case 60: c=projector(uv,p,t,pulse); page.y+=.022*p.x*p.x;
                 ink=float3(1.16,1.06,.85); break;
        case 61: c=chapel(q,t); ink=float3(1.03,1.08,1.17); break;
        case 62: c=orchard(p,t,seed); ink=float3(1.16,1.09,.95); break;
        case 63: c=express(p,t,seed); page.y-=p.x*.039; break;
        default: c=display(q,t,seed,pulse); ink=float3(1.12,1.,.97); break;
    }
    if(reflection){
        float2 mirror=q/float2(aspect,1.)+.5;
        float shine=float(writing.sample(sampleInk,mirror).a);
        c=(c+.46*shine*ink)*(.37+.28*noise(float2(p.y*250.,t)))+float3(.012,.01,.028);
    }
    float bloom=float(haze.sample(sampleInk,page).r)*s.cue.y;
    float shade=float(writing.sample(sampleInk,page-float2(.002,.007)).a);
    c*=1.-.53*shade;
    c+=ink*bloom*(id==62?.055:.29);
    c*=.91+.11*s.clock.w-.61*dot(uv-.5,uv-.5);
    return {saturate(c),ink,page};
}
}

static LitStage illuminate(Room::Frame v, constant Room::Scene& s,
                          texture2d<half> writing, texture2d<half> haze){
    using namespace Room;
    int id=int(s.clock.y),family=id/6;
    if(id>=60) return Lantern::light(v,s,writing,haze,id);
    float seed=s.clock.z+float(id)*3.7;
    float t=s.clock.x;
    float aspect=s.screen.x/s.screen.y;
    float2 uv=v.uv;
    float horizon=(family==0?.66:family==3?.764:family==8?.68:.692);
    if(id==1 || id==38)horizon=.62;
    if(id==18 || id==23)horizon=.72;
    if(id==2) horizon=.697;
    if(id==4) horizon=.604;
    if(id==30) horizon=.713;
    if(id==31) horizon=.748;
    if(id==33) horizon=.634;
    if(id==51) horizon=.772;
    if(id==53) horizon=.576;
    if(id==9) horizon=.724;
    if(id==7) horizon=.743;
    float portrait=1.-smoothstep(.64,1.21,aspect);
    // The envelope is continuous across lines. Only the local practical
    // lights answer a particular accented word. Reduced motion is static.
    float role=s.cue.w, answer=smoothstep(2.,3.,role), reprise=smoothstep(3.,4.,role);
    float pulse=saturate(s.cue.x), light=saturate(s.clock.w);
    Mount m=mount(id,t,seed,portrait,light);
    float2 q=sheet(uv,m,aspect);
    float2 p=float2((uv.x-.5)*max(.92,aspect),uv.y-horizon);
    float drift=sin(.144*t+seed)*.024;
    p.x+=drift;
    bool reflect=family==0 || family==1 || id==17 || id==38 || (family==8 && id!=53 && id!=51);
    bool streetWet=family==1 && id!=9;
    bool mirror=reflect && p.y>0.;
    float2 sky=p, shift=0.;
    float2 reflected=uv;
    if(mirror) {
        // Both direct and mirrored rays intersect the same lacquered post,
        // frond or cabin. A broken wave normal perturbs the entire reflection.
        float rip=noise(float2(p.x*11.,p.y*161.-t*1.25))-.5;
        float fine=noise(float2(p.x*41.+.19*t,p.y*392.+.46*t))-.5;
        float slope=(rip+.391*fine)*smoothstep(-.039,.31,p.y);
        shift=float2(.059*slope,.188*slope);
        if(streetWet) shift*=.392;
        sky=float2(p.x,-p.y)+shift;
        reflected=float2(uv.x+shift.x/max(.92,aspect),horizon+sky.y);
    }
    float2 reflectedSheet=mirror ? sheet(reflected,m,aspect):q;
    float3 neon=mix(s.dye.rgb,s.light.rgb,.38);
    // Vary the world with the same sleeve colour as its paired print.
    // Keep the lighting cue intact even when the album is nearly achromatic.
    float sun=(sin(seed*3.19)<0.?-1.:1.)*(.41-.13*portrait+.088*sin(seed));
    bool night=id==1 || id==3 || family==1 || id==12 || family==3 || family==4 || id==39 || id==40 || id==48 || id==50 || id==59;
    float3 top=night?float3(.006,.013,.049):float3(.035,.109,.223);
    float3 dusk=night?float3(.093,.199,.38):float3(.98,.45,.21);
    if(family==2)dusk=id==13?float3(.79,.39,.45):float3(.21,.51,.31);
    if(family==6 && !night)dusk=float3(.64,.76,.89);
    if(family==9 && id!=59)dusk=float3(1.,.57,.46);
    if(id==8 || id==23)dusk=float3(.94,.135,.039);
    if(id==15)dusk=float3(.96,.66,.31);
    if(id==16)dusk=float3(.96,.48,.09);
    if(id==17)dusk=float3(.36,.67,.77);
    if(id==4 || id==56) dusk=float3(.89,.42,.57);
    if(id==33 || id==35)dusk=float3(.42,.29,.74);
    if(id==51)dusk=float3(.397,.613,.462);
    if(id==53) {top=float3(.023,.051,.12); dusk=float3(1.,.394,.235);}
    if(id==32 || id==19)dusk=float3(.9,.21,.04);
    if(id==6 || id==21 || id==22)dusk=float3(.43,.05,.59);
    if(id==2 || id==5 || id==55)dusk=float3(.15,.61,.73);
    if(family==3 || family==7 || id==10 || id==9)sun=2.;
    dusk=mix(dusk,neon*length(dusk)*.64,.28);
    top=mix(top,s.dye.rgb*length(top)*.58,.24);
    float3 c=0.;
    float altitude=night?-.481:-.139;
    float radius=night?.041:.076;
    if(family==4 || id==13 || id==59) sun=2.;
    if(id==1 || id==3 || id==39 || id==40) altitude=-.51;
    if(id==38) { dusk=float3(.079,.381,.411); sun=2.; }
    if(id==3) sun=-.618+.29*portrait;
    if(id==14 || id==15 || id==16) {
        altitude=id==14?-.502:-.196;
        sun=(id==14?1.:-1.)*min(.645,max(.92,aspect)*.386);
        radius=.051;
    }
    if(id==0 || id==1 || id==4 || id==5 || id==17 || id==32 || id==38 || id==54 || id==55 || id==56 || id==57 || id==58)
        sun=(sun<0.?-1.:1.)*min(.633,max(.92,aspect)*.38);
    if(id==56 || id==57 || id==58) { altitude=-.083; radius=.062; }
    if(id==54 || id==55) { altitude=-.141; radius=.057; }
    if(id==55) { sun=.318*max(.92,aspect); altitude=-.04; radius=.039; }
    if(id==58) { sun=-.384*max(.92,aspect); altitude=-.128; radius=.071; }
    float openWater=1.;
    if(id==0) {sun=-abs(sun); radius=.064;}
    if(id==53) {sun=.52-.213*portrait; radius=.048; altitude=-.06;}
    if(id==31) {sun=-.429+.121*portrait; radius=.122; altitude=-.203;}
    if(id==30 || id==33) {sun=(id==30?.62:-.63)*(1.-.56*portrait); radius=id==30?.08:.04;}
    if(id==4) {sun=abs(sun); radius=.063;}
    if(id==5) altitude=-.198;
    if(id==9) {
        c=gate(sky,reflectedSheet,t,seed,portrait,neon,light,pulse,answer,reprise);
    } else if(id==2) {
        sun=-.385+.083*portrait;
        c=cove(sky,t,seed,portrait,neon,sun,light,aspect);
    } else if(id==7) {
        c=lastTram(sky*float2(aspect/max(.92,aspect),1.),reflectedSheet,neon,t,seed,pulse,light);
        sun=2.;
    } else if(id==20) {
        c=velvet(uv,t,seed,neon,light,pulse,answer,reprise,aspect,portrait,min(1.,aspect)/s.screen.z);
    } else if(id==4) {
        c=jetty(uv,t,aspect,seed,light,pulse,portrait,neon,openWater);
    } else if(id==54) {
        c=balloonValley(uv,q,t,seed,aspect,portrait,neon,light,pulse,reprise);
    } else if(id==39) {
        c=observatory(uv,q,t,seed,aspect,portrait,neon,light,pulse,reprise);
    } else if(id==37) {
        c=alpine(p,q,t,seed,neon,light,portrait);
    } else if(id==45) {
        c=kelpForest(p,t,seed,portrait,neon,light,pulse);
    } else {
        c=atmosphere(sky,top,dusk,t,seed,sun,altitude,radius*(1.-portrait*.19),aspect/max(.92,aspect));
        switch(family) {
            case 0:c=coast(sky,c,id,t,seed,portrait);break;
            case 1:c=street(sky,c,id,t,seed,neon);break;
            case 2:c=garden(p,q,c,id,t,seed);break;
            case 3:c=concert(p,c,id,t,neon,pulse,aspect);break;
            case 4:c=celestial(p,c,id,t,seed,neon,aspect,light);break;
            case 5:c=desert(p,q,c,id,t,seed,neon,light);break;
            case 6:c=mountainPass(uv,sky,q,t,seed,id,aspect,portrait,light,pulse,1./s.screen.z,neon);break;
            case 7:c=underwater(p,q,id,t,seed,neon);break;
            case 8:{
                float speed=id==50 ? t*.087:0.;
                if(id==53) {
                    // Layers of cirrus below the wing instead of a skyline.
                    float2 air=float2(p.x*.79+t*.008,p.y);
                    float curl=noise(air*float2(4.,15.))+.36*noise(air*float2(12.,55.));
                    float bank=p.y+.044*curl+.015*sin(air.x*5.9);
                    float3 cloud=mix(float3(.053,.082,.143),float3(.412,.367,.437),saturate(curl+.21-2.*p.y));
                    cloud+=dusk*.56*glint(bank-.036,.039);
                    c=mix(c,cloud,smoothstep(-.007,.127,bank));
                    c+=.28*dusk*glint(bank-.031,.006);
                } else if(id==51) {
                    c=peaks(sky,c,float3(.031,.17,.131),seed,.78,false);
                    c=mix(c,float3(.019,.08,.065),smoothstep(-.12,.16,p.y));
                } else {
                    float scale=id==49?.69:id==52?1.57:1.;
                    c=buildings(sky*float2(scale,id==49?1.57:1.)+float2(speed,0.),t,seed,false,c);
                }
                break;
            }
            default:c=air(p*float2(aspect/max(.92,aspect),1.),c,id,t,seed,neon,pulse,aspect);break;
        }
    }
    bool signboard=(id==6 || id==8 || id==11 || id==18 || id==19 || id==23);
    if(signboard)c=signFrame(reflectedSheet,c,neon,pulse,t,id);
    if(mirror && id!=17 && id!=4) {
        float2 ripple=0.;
        c=water(p,c,t,sun,dusk,seed,ripple,id);
        if(id==0 || id==2) {
            float wash=.235+.025*sin(t*.63)+.035*sin(p.x*6.+t*.22)+ripple.y*.154;
            float foam=glint(p.y-wash,.006)*(.27+.73*noise(p*float2(114.,213.)));
            c=mix(c,float3(.076,.051,.054),smoothstep(wash,wash+.064,p.y));
            c+=float3(.7,.76,.78)*foam*.45;
        }
        if(id==9)c+=float3(.96,.44,.15)*glint(abs(reflectedSheet.x)-.554,.044)*.124;
    }
    if(id==7)c=tramFrame(q,c,neon,t,portrait);
    if(family==2)c=foliage(p,c,id,t,s.dye.rgb);
    if(family==3 && id!=20) {
        float crowdY=p.y-.113-.026*portrait;
        float silhouettes=people(float2(p.x*aspect/max(.92,aspect),crowdY),t,seed,id==23);
        c=mix(c,float3(.011,.008,.024),silhouettes);
        if(id==23)c+=float3(.98,.05,.006)*stars(p*float2(.9,1.3),t,37.)*silhouettes*.43;
    }
    if(family==8)c=pane(p,uv,c,id,t,aspect,light,neon);
    if(id==28) {
        float2 station=abs(uv-.5);
        float rim=max(station.x+.23*station.y,station.y+.23*station.x);
        c=mix(c,float3(.012,.016,.028),smoothstep(.482,.49,rim));
        c+=float3(.17,.46,.67)*exp(-abs(rim-.505)*166.);
        c*=1.-.88*step(.417,station.x)*step(station.y,.42);
    }
    if(id==10) {
        float r=length(p*float2(.84,1.));
        c+=.22*float3(.17,.75,1.)*exp(-abs(fract(r*8.-t*.31)-.5)*24.)*smoothstep(.27,.72,r);
    }
    if(id==23) {
        c*=.89+.11*sin(uv.y*726.);
        float2 d=float2(p.x+t*.013,p.y-.129);
        float group=people(d*float2(.44,.52),t*.41,seed+39.,true);
        c=mix(c,float3(.004,.007,.012),group*.93);
        c+=.16*float3(1.,.2,.04)*stars(p+t*float2(-.04,.059),t,41.);
    }
    if(id==48) {
        float2 d=float2(fract(uv.x*1.7+t*.19)-.5,uv.y-.54);
        c+=glow(d,.021)*float3(.94,.32,.19);
    }
    if(id==0 || id==57 || id==38) {
        // Keep wings away from the reading area, including the descenders.
        float lane=smoothstep(.255,.337,abs(uv.x-.5));
        if(id==57) lane=max(lane,smoothstep(.5,.617,uv.y));
        c=mix(c,flock(p,c,t,seed,id==57?1.43:.87),lane);
    }
    if((family==7 && id!=45) || id==48 || id==8 || id==6 || id==59) {
        float2 falling=p*float2(38.,14.);
        falling.y+=t*(family==7?.81:-1.75);
        falling.x+=.63*sin(p.y*2.+t*.49);
        float f=rand2(floor(falling));
        float2 d=fract(falling)-.5;
        bool rain=id==48 || id==6 || id==59;
        float dotMask=disk(d*float2(1.,rain?.22:2.56),rain?.024:.086);
        c+=dotMask*step(.81,f)*(.33+.17*sin(f*67.))*neon;
    }

    // Deform the projected phrase as one sheet, preserving its spacing.
    if(id==2) {
        q.y+=.0045*sin(q.x*8.+t*.47)+.0012*sin(q.x*33.-t*.58);
        q.x+=.0013*cos(q.y*21.+t*.41);
    }
    if(family==7) {
        q+=.004*float2(sin(16.*q.y+t*.62),cos(q.x*12.+t*.53));
        q.y+=.006*sin(q.x*6.+t*.41);
    }
    if(family==9) q.y+=.017*sin(t*.43+q.x*4.);
    if(family==5 && id!=35) q.y+=.012*sin(q.x*5.+seed+.23*t);
    if(family==4 && id!=28) q.y+=.171*q.x*q.x;
    if(id==39) q.y+=.275*q.x*q.x;
    if(id==19) q.x+=.003*sin(q.x*34.+q.y+.17*t);
    if(family==2)q.x+=.006*sin(t*.53+q.y*4.);
    if(id==9) {
        q*=1.073+.052*portrait;
        q.y+=.009;
        q.x+=.0025*sin(q.x*31.+q.y*2.+t*.37);
    }
    if(id==37) q.y+=.014*q.x*q.x;
    float2 tex=q+.5;
    float blur=s.cue.y*float(haze.sample(sampleInk,tex).r);
    float2 relief=float2(.0021*sin(t*.31+seed)+.003*m.yaw,.0041)+q*.001;
    float cast=float(writing.sample(sampleInk,tex-relief).a);
    float edge=float(writing.sample(sampleInk,tex-relief*.47).a);
    if(mirror && id!=7 && family!=8 && openWater>.0) {
        float2 echo=sheet(float2(reflected.x,reflected.y-p.y*.62),m,aspect);
        if(id==9) echo=echo*(1.073+.052*portrait)+float2(0.,.009);
        echo+=.5;
        float4 reflection=float4(writing.sample(sampleInk,echo));
        float spread=s.cue.y*float(haze.sample(sampleInk,echo).r);
        float glimmer=glint(shift.y,.026);
        float gain=(streetWet?.34:.59)*exp(-1.89*p.y)*(.54+.46*glimmer);
        gain*=smoothstep(.011,.056,p.y)*(.66+.34*noise(float2(p.x*41.+t*.24,p.y*301.-.52*t)));
        c+=(reflection.rgb+neon*.34*spread)*gain*openWater;
    }
    if(((family==5 && id!=35) || id==36 || id==40) && p.y>0.) {
        // Dry ground receives pooled, wind-broken penumbra. Integrate across
        // the glyphs and project away from the sun, never a water reflection.
        float depth=p.y+.021*sin(tex.x*12.+seed)+.011*sin(tex.x*26.+p.y*43.);
        float2 shade=float2(tex.x+sign(sun)*depth*.51,.5+(horizon-m.centre.y-depth*2.42)/m.scale);
        float2 spread=float2(.048+.18*p.y,.059+.31*p.y);
        float umbra=0.;
        for(int i=0;i<9;i++) {
            float j=float(i)-4.;
            float2 tap=float2(j*.227, sin(.97*j));
            umbra+=float(writing.sample(sampleInk,shade+tap*spread).a);
        }
        c*=1.-.038*umbra*smoothstep(0.,.085,p.y)*exp(-1.43*p.y);
    }
    // The lighting mask comes from the actual lyric, including translated
    // lines. Downplay anything competing at the stroke before printing it.
    float3 pigment=mix(float3(1.,.969,.939),neon,.126);
    // A single continuous penumbra. Four widely displaced copies of
    // the mask used to look like repeated dark type against a sunset.
    float spread=blur;
    if(s.cue.y>.5) {
        float2 d=1.48/float2(haze.get_width(),haze.get_height());
        spread=.28*blur;
        for(int i=0;i<4;i++) {
            float2 offset=float2(i%2==0?-1.:1.,i<2?-1.:1.)*d;
            spread+=.18*float(haze.sample(sampleInk,tex+offset).r);
        }
    }
    float luminous=(family==1 || family==3 || family==8 || family==7) ? 1.:.48;
    float shield=exp(-dot(q*float2(1.,1.45),q*float2(1.,1.45))*4.);
    c*=1.-.311*shield;
    bool skyPrint=family==0 || family==4 || family==9 || id==39;
    float under=saturate(blur*.71+spread*.93);
    if(id==36 || id==38 || id==40 || id==41 || id==55 || id==58) {
        float exposure=smoothstep(.091,.42,dot(c,float3(.2126,.7152,.0722)));
        c*=1.-.43*exposure*saturate(2.2*spread+.57*cast);
    }
    c*=1.-(skyPrint?.315:.47)*under;
    c*=1.-(skyPrint?.098:.311)*max(edge,cast);
    c+=neon*luminous*(.119*blur+.104*spread)*(1.+.36*pulse);
    if(family==4 || id==39) {
        float flare=.074+.161*glint(q.x+.19*sin(.227*t)+q.y*.116,.038);
        pigment=mix(float3(.849,.953,1.11),float3(1.106,.901,.773),reprise*(.31+.46*pulse))+flare;
        c+=neon*(.247*spread+.127*blur);
    }
    if(id==39 || family==4) {
        // Short diffraction spikes at sampled points on real, moving strokes.
        // Nearby starlight comes from the exact same ink map.
        float2 grid=float2(max(.78,aspect)*15.,15.);
        float2 cell=floor(tex*grid);
        float rnd=rand2(cell+float2(seed,17.));
        float2 pin=(cell+.21+.58*float2(rnd,fract(27.*rnd)))/grid;
        float2 star=(tex-pin)*float2(max(.78,aspect),1.);
        float visible=float(writing.sample(sampleInk,pin).a);
        float sparkle=.26+.86*powr(strain(t*1.73+rnd*35.),4.);
        float beams=glint(star.x,.00091)*glint(star.y,.012)+glint(star.y,.00074)*glint(star.x,.013);
        float3 atlas=mix(float3(.327,.672,1.),float3(1.,.724,.419),rnd);
        c+=atlas*(sparkle*visible*(beams*1.38+.92*glow(star,.0045))+.341*spread);
        pigment+=.158*float3(.51,.62,1.)*glint(q.x-.123*cos(t*.44),.119);
    }
    if(id==6 || id==8 || id==11 || id==23) {
        float3 gas=id==6?float3(.252,.834,.928):float3(.96,.448,.176);
        c+=gas*(.389*spread+.17*blur);
        pigment=mix(float3(1.021),gas,.226)+.114;
    }
    if(family==5) {
        pigment=mix(float3(1.12,.961,.798),float3(1.08,.886,.624),smoothstep(-.03,.146,q.y));
        pigment*=.935+.117*noise(tex*float2(127.,219.));
        c+=.104*float3(.917,.395,.096)*spread;
    }
    if(id==9) {
        pigment=float3(1.11,1.034,.883);
        c+=float3(.88,.46,.19)*(.125*edge+.28*spread);
    }
    if(id==2 || id==4 || family==7) {
        // The water and letter share a moving caustic. A small gradient
        // of the live alpha texture gives a beveled, refracting edge even
        // on a connected script, without requiring a second atlas.
        float2 dp=1.8/float2(writing.get_width(),writing.get_height());
        float L=float(writing.sample(sampleInk,tex-float2(dp.x,0)).a);
        float R=float(writing.sample(sampleInk,tex+float2(dp.x,0)).a);
        float U=float(writing.sample(sampleInk,tex-float2(0,dp.y)).a);
        float D=float(writing.sample(sampleInk,tex+float2(0,dp.y)).a);
        float edgeLight=.158*(R-L)+.237*(D-U);
        float f=caustic(tex*float2(4.7,8.)+float2(t*.11,0.),t);
        float gleam=.5+.5*cos(41.*q.x+6.*sin(q.x*11.+t*.32)+t*.41);
        float3 lower=(family==0?float3(.936,.788,.546):float3(.332,.858,.721));
        pigment=mix(float3(.951,.99,.967),lower,smoothstep(-.03,.126,q.y)*.67);
        pigment+=float3(.128,.154,.163)*(gleam+f)+edgeLight;
        c+=lower*(.31*saturate(edgeLight)+.31*spread);
        c+=neon*(.18+.12*f)*glint(q.y+.021*sin(t*.32+q.x*4.),.016)*spread;
    }
    if(family==8 || id==7) {
        // Off-axis glass reflects the broad light around a stroke. A second
        // sharp alpha copy reads like an unintended duplicate at TV scale.
        float2 glare=tex+float2(.0037,.002);
        c+=neon*.116*float(haze.sample(sampleInk,glare).r)*s.cue.y;
    }
    if(id==7) {
        pigment=float3(.917,1.146,1.136);
        c+=.163*float3(.117,.719,.808)*spread;
    }
    if(id==20) {
        // Let the lettering throw a broken column of light across the wood.
        // The diffuse image starts at the back wall, clear of the upper words.
        float floor=uv.y-.748;
        if(floor>0. && s.cue.y>.5) {
            float ripple=noise(uv*float2(231.,1247.))-.5;
            float2 wash=float2(tex.x+.016*ripple,1.-floor*5.37+.041*ripple);
            float reflectedInk=float(haze.sample(sampleInk,wash).r);
            float bloom=float(haze.sample(sampleInk,wash+float2(0.,.062)).r)
                +float(haze.sample(sampleInk,wash-float2(0.,.062)).r);
            float falloff=glint(floor-.107,.092)*(.78+.452*ripple);
            float clearStage=1.-smoothstep(.40,.56,uv.x)*(1.-smoothstep(.09,.145,floor));
            c+=mix(float3(.947,.74,.569),neon,.29)*(.513*reflectedInk+.122*bloom)*falloff*clearStage;
        }
        float lightBar=q.x+.417*q.y-.364*sin(.401*t);
        // Dust catches a little light on the projector side of a stroke.
        float sheen=.985+.193*glint(lightBar,.073)+.021*strain(q.y*681.);
        if(s.cue.y>.5 && uv.y<.64) {
            float2 ray=float2(.041/max(aspect,.61),-.073);
            float plume=0.;
            for(int i=1;i<=4;i++){
                float f=float(i)*.25;
                plume+=float(haze.sample(sampleInk,tex-ray*f).r)*(1.-f*.86);
            }
            c+=mix(float3(1.,.715,.491),neon,.35)*plume*(.052+.077*glint(lightBar,.092));
        }
        pigment=mix(float3(1.066,.989,.899),float3(1.18,1.062,.918),reprise)*sheen;
        c+=float3(.829,.521,.304)*(.102*edge+.148*spread);
    }
    if(id==37) {
        pigment=float3(1.096,1.037,.924);
        c+=.241*float3(.187,.043,.04)*spread;
    }

    c=printLight(c);
    c*=1.-.51*dot(uv-.5,uv-.5);
    return {c,pigment,tex};
}
static half4 exposeStage(float3 c, float3 pigment, float4 label, float2 pixel, int id) {
    c+=.016*(Room::rand2(floor(pixel))-.5);
    // Keep emission independent of the vignette and of any near-plane
    // furniture. This is the last blend, so no post or slat cuts a stroke.
    float3 ink=label.rgb*pigment*1.053;
    if(label.a>.006) {
        // A muted sleeve can yield an accent close to the horizon colour.
        // Keep the coloured edge and raise only the amount of light needed.
        float luma=dot(ink,float3(.2126,.7152,.0722))/label.a;
        float sky=dot(c,float3(.2126,.7152,.0722));
        float floor=.593+.299*sky;
        if(id==20) floor=max(floor,.747+.182*sky);
        if(id==36 || id==38 || id==40 || id==41 || id==55 || id==58)
            floor=max(floor,.784+.178*sky);
        float gain=clamp(floor-luma,0.,.47);
        ink+=gain*label.a*mix(float3(1.),pigment,.36);
    }
    c=c*(1.-label.a)+ink;
    return half4(half3(saturate(c)),1.h);
}

fragment half4 environmentFragment(Room::Frame v [[stage_in]],constant Room::Scene& s [[buffer(0)]],
                    texture2d<half> writing [[texture(0)]],texture2d<half> haze [[texture(1)]]){
    LitStage a=illuminate(v,s,writing,haze);
    return exposeStage(a.room,a.ink,float4(writing.sample(Room::sampleInk,a.page)),v.position.xy,int(s.clock.y));
}

// tvOS. The two 8-bit targets carry colour, never glyph coverage. Store
// coordinates in UNORM16 so a moving edge can't snap between half-float UVs.
struct StagePlates {
    half4 room [[color(0)]];
    half4 ink [[color(1)]];
    float2 page [[color(2)]];
};
fragment StagePlates sceneryFragment(Room::Frame v [[stage_in]],constant Room::Scene& s [[buffer(0)]],
                    texture2d<half> writing [[texture(0)]],texture2d<half> haze [[texture(1)]]) {
    LitStage a=illuminate(v,s,writing,haze);
    return {half4(half3(a.room),1.h),half4(half3(a.ink*.5),1.h),a.page*.5+.25};
}

fragment half4 finishStageFragment(Room::Frame v [[stage_in]],constant Room::Scene& s [[buffer(0)]],
                    texture2d<half> writing [[texture(0)]],texture2d<half> room [[texture(1)]],
                    texture2d<half> ink [[texture(2)]],texture2d<float> page [[texture(3)]]) {
    constexpr sampler linearEdge(filter::linear,address::clamp_to_edge);
    float2 tex=page.sample(linearEdge,v.uv).rg*2.-.5;
    float4 label=float4(writing.sample(Room::sampleInk,tex));
    float3 c=float3(room.sample(linearEdge,v.uv).rgb);
    float3 pigment=2.*float3(ink.sample(linearEdge,v.uv).rgb);
    return exposeStage(c,pigment,label,v.position.xy,int(s.clock.y));
}
