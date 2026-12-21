#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

// Local analytic flow, evaluated at the song clock to make a seek reproducible.
static float hash21(float2 p) {
    float3 v=fract(float3(p.xyx)*float3(0.1031,0.11369,0.13787));
    v+=dot(v,v.yzx+19.19);
    return fract((v.x+v.y)*v.z);
}
static float grain(float2 p) {
    float2 b=floor(p),f=fract(p);
    f=f*f*(3.-2.*f);
    return mix(mix(hash21(b),hash21(b+float2(1,0)),f.x),
               mix(hash21(b+float2(0,1)),hash21(b+1.),f.x),f.y);
}
static float2 velocity(float2 p,float t) {
    // Divergence-free curl of a sum of translated waves.
    float2 a=sin(p.yx*float2(2.3,2.8)+float2(t,-t*0.83));
    float b=sin(dot(p,float2(1.9,2.1))+t*.64);
    return a*float2(0.37,-0.33)+float2(0.24,-0.22)*b;
}
static float2 pigment(float2 p,float t){
    for(int i=0;i<4;++i) p-=0.38*velocity(p,t-float(i)*0.38);
    return p;
}
[[ stitchable ]] half4 aksaraLight(float2 pos, SwiftUI::Layer layer,float2 size,
                                  float4 motion,float4 lens,half4 dye,half4 highlight,float4 story) {
    float t=motion.x, energy=motion.y, turn=motion.z, power=motion.w;
    int kind=int(lens.x), treatment=int(lens.y);
    float2 uv=pos/size;
    float2 p=(pos-size*0.5)/min(size.x,size.y);
    float2 q=pigment(p*1.5+float2(lens.z,0.), t);
    float depth=grain(q*1.7+t*0.18);
    float2 shift=0.;
    float glow=0., haze=0., dispersion=0.;
    float radius=length(p);
    float focus=smoothstep(0.16,0.85,radius);
    if(kind==0) {
        // Surface normals focus highlights into fine caustics below the horizon.
        float horizon=treatment==1 ? 0.63:0.30;
        float band=smoothstep(horizon,horizon+0.13,uv.y);
        float2 wave=float2(sin(q.y*14.+t),cos(uv.y*154.+q.x*9.+t*1.6));
        shift=band*(wave*float2(4.,1.7)+velocity(p,t)*3.);
        float r=sin(q.x*7.+wave.y)+sin(q.y*8.+t+wave.x);
        glow=band*0.26/(1.+55.*r*r);
        haze=(1.-band)*0.115*depth;
        if(treatment==1 && uv.y>horizon) {
            // The projected ripples grow toward the eye. The path of specular
            // highlights follows the lunar disc, even when the camera moves.
            float y=uv.y-horizon;
            float inv=1./(0.095+y);
            float2 plane=float2((uv.x-lens.w)*inv*4.,inv*21.-t*1.3);
            float swell=grain(plane*.38+float2(t,0.));
            float crest=grain(plane+float2(t*.6,swell*5.));
            float streak=(uv.x-lens.w)+(swell-.5)*(.04+.29*y);
            float reflection=exp(-abs(streak)*inv*4.4);
            float glimmer=smoothstep(.45,.86,crest);
            glow=glow*.46+(.14+.78*glimmer)*reflection+.078*glimmer;
            shift.x+=band*(crest-.5)*11.;
            shift.y+=band*(swell-.5)*3.8;
            haze=.055*(1.-band);
        }
    } else if(kind==1) {
        // A slowly moving sheet of refractive glass.
        float d=p.x*0.72+p.y*0.5+0.29*sin(t*0.68+q.y)-0.28*turn;
        float edge=exp(-abs(d)*36.);
        float sheet=smoothstep(-0.12,0.06,d);
        shift=(sheet-.35)*velocity(p,t)*19.;
        dispersion=edge*3.4+0.5;
        glow=0.34*edge+0.06*sheet; haze=depth*0.12;
        if(treatment==4){
            float rib=sin(92.*d+2.2*depth);
            float strip=smoothstep(-.12,.04,d)*(1.-smoothstep(.11,.33,d));
            dispersion+=2.5*strip*(1.+rib);
            shift+=float2(5.4,2.5)*rib*strip;
            glow+=strip*(.12+.09*cos(92.*d+2.2*depth));
        }
    } else if(kind==2) {
        float ink=grain(q*3.+depth*2.);
        float streak=0.5+0.5*sin(ink*8.+q.y*7.+t);
        haze=depth*(0.16+0.24*streak);
        glow=0.16*pow(streak,8.)*focus;
        shift=velocity(q,t)*9.;
        if(treatment==3){
            // A folded filament field. Sum translucent layers along the curl
            // instead of stretching a still texture.
            float flux=0., rim=0.;
            float2 flow=q*.55;
            for(int j=0;j<5;j++){
                float z=float(j)*.16;
                flow+=velocity(flow*.87,t*.58+z)*.17;
                float line=p.y+.20*sin(flow.x*2.3+t*.4+z)
                    +.16*cos(flow.y*3.1+z*1.6-t*.38)+.22*turn+.14*(z-.32);
                float stripe=sin(line*146.+ink*3.4+z);
                flux+=exp(-abs(line)*13.)*(.12+.04*stripe);
                rim+=.15/(1.+line*line*13200.);
            }
            haze+=flux*.56;
            glow+=rim+flux*.44;
        }
    } else {
        // Integrate soft shafts through successive layers of mist.
        float2 source=float2(.55+.33*sin(t*.31),-.28);
        float2 ray=uv-source;
        float slope=ray.x/(0.2+ray.y);
        float sum=0.;
        for(int i=0;i<4;++i) {
            float z=float(i)*0.27;
            sum+=grain(float2(slope*10.+z+t*.35,depth+z*2.-t*.12));
        }
        glow=0.24*pow(sum*.25,2.25)*(1.-uv.y*.65);
        haze=depth*0.16;
        if(treatment==2) {
            float2 sky=float2(p.x*.9+p.y*.62,p.y*2.3)+float2(t*.046,lens.z);
            float cloud=.56*grain(sky*2.)+.29*grain(sky*5.7+depth)+.15*grain(q*9.);
            float nebula=smoothstep(.47,.86,cloud);
            haze=.05*depth+.34*nebula;
            float2 stars=p*83.+float2(t*.19,t*.078);
            float sparkle=hash21(floor(stars));
            float brightness=smoothstep(.962,.999,sparkle)*(.50+.45*sin(sparkle*371.+t*1.4));
            glow+=brightness*exp(-68.*dot(fract(stars)-.5,fract(stars)-.5))*(.44+nebula);
        } else if(treatment==5) {
            float veil=uv.y-.63-.09*sin(uv.x*4.+t*.26)-.07*turn;
            float fog=grain(float2(uv.x*4.-t*.16,uv.y*14.+depth));
            haze+=.39*fog*exp(-abs(veil)*10.);
            glow+=.18*fog*exp(-abs(veil+.055)*18.);
        }
    }
    float drive=power*(.42+energy*.58);
    float2 center=clamp(pos+shift*drive,float2(1.),size-1.);
    half4 v=layer.sample(center);
    if(kind==1){
        v.r=layer.sample(clamp(center+float2(dispersion,0.)*drive,float2(1.),size-1.)).r;
        v.b=layer.sample(clamp(center-float2(dispersion,0.)*drive,float2(1.),size-1.)).b;
    }
    float blur=focus*drive*1.7;
    if(blur>.36) {
        half4 fog=(layer.sample(center+float2(blur,0))+layer.sample(center-float2(blur,0))
            +layer.sample(center+float2(0,blur))+layer.sample(center-float2(0,blur)))*0.25h;
        v=mix(v,fog,half(0.65*focus));
    }
    float3 c=float3(v.rgb);

    // Leave the brightest line of the score on a physical contour. The
    // contour is continuous in song time even when the lyric layer is empty.
    int plate=int(story.x);
    float dawn=story.y, strike=story.w;
    float e=energy*(.84+.16*dawn);
    float3 gold=mix(float3(dye.rgb),float3(highlight.rgb),.57);
    float3 silk=mix(gold,float3(1.,.85,.63),.23);
    float3 emissive=0.;
    if(plate==20) {
        float2 d=(uv-float2(.8,.84))*size/min(size.x,size.y);
        float ring=length(d);
        float a=atan2(d.y,d.x);
        float crest=cos(a*4.2-t*.8)+.23*cos(13.*a+depth*2.);
        float arc=smoothstep(-3.1,-2.25,a)*(1.-smoothstep(-1.44,-.39,a));
        float edge=ring-.74-.008*sin(22.*a+t);
        float leaf=exp(-abs(edge)*14.)*pow(saturate(.46+.48*crest),3.);
        float hair=exp(-abs(edge)*520.)+exp(-abs(edge-.018)*320.)*.36;
        emissive+=silk*arc*(leaf*.42+hair*.59)*(.55+e);
        float fine=sin(330.*ring+depth*2.)*sin(109.*a);
        c+=fine*.029*smoothstep(.16,.52,ring)*arc;
        c*=1.-.64*smoothstep(.02,.57,.58-uv.x);
    } else if(plate==32 || plate==10) {
        // A long exposure. Light paths and their red tail lamps cross a dark rail.
        for(int i=0;i<5;i++) {
            float k=float(i);
            float ease=uv.x+.08*sin(t*.68+k);
            float bend=.80-.49*(ease*ease)+.11*sin(uv.x*3.+t*.66+k*.07);
            float y=uv.y-bend-.015*k+.008*sin(t+13.*uv.x+k);
            float head=fract(.14*t+.25*k);
            float streak=exp(-abs(uv.x-head)*5.0);
            float lines=.62*exp(-abs(y)*540.)+.19*exp(-abs(y)*53.);
            float3 pigment=i%2==0 ? float3(dye.rgb) : float3(highlight.rgb);
            emissive+=pigment*lines*streak*(.52+e);
        }
        c*=1.-.35*exp(-abs(p.y)*4.);
    } else if(plate==16 || plate==14 || plate==28) {
        // Stained glass and leaf shadow. Open the aperture on the return.
        float u=uv.x+.36*uv.y+.036*sin(t*.58+uv.y*5.);
        float beam=pow(saturate(cos(25.*u+.6*sin(t))+depth*.53-.29),3.);
        float window=exp(-abs(u-.86)*3.)*(1.-uv.y);
        float fog=grain(q*1.6+t*.02);
        emissive+=silk*window*beam*(.21+.72*e)*(.43+fog);
        c*=.83+.21*beam;
        float2 dust=(p+float2(t*.003,-t*.023))*57.;
        float star=hash21(floor(dust));
        emissive+=silk*window*smoothstep(.87,1.,star)*exp(-35.*dot(fract(dust)-.5,fract(dust)-.5));
    } else if(plate==21 || plate==41 || plate==26) {
        // Offset ink trapped in the tooth of uncoated stock.
        float tooth=hash21(floor(pos*1.43));
        float print=grain(p*125.+depth)*.55+tooth*.45;
        c*=.94+.115*print;
        float2 point=uv-float2(.81,.25);
        float radius=length(point*size/min(size.x,size.y));
        float halo=1.-smoothstep(.183,.185,radius-e*.048);
        float hatch=smoothstep(-.25,.3,sin(p.y*355.+t));
        if(plate!=21) c=mix(c,float3(dye.rgb)*.88,halo*(.15+.36*hatch));
    } else if(plate==0 || plate==7 || plate==53 || plate==6) {
        // Horizon diffraction. Leave the central sky clear.
        float horizon=plate==7 ? .63 : .68;
        float delta=uv.y-horizon;
        float gleam=exp(-abs(delta)*25.)+.37*exp(-abs(delta)*430.);
        emissive+=silk*gleam*exp(-abs(uv.x-lens.w)*4.)*(.28+.7*e);
    }
    float ambient=power*(.41+.59*energy);
    c=mix(c,float3(dye.rgb),ambient*haze);
    c+=power*emissive*(1.-c)*(.93+.07*strike);
    c+=ambient*glow*float3(highlight.rgb)*(1.-c);
    // Preserve deep blacks during the verse and open the highlights at the refrain.
    c*=1.+power*(energy-.47)*.29;
    c*=1.-drive*(story.z>.5 ? .11:.27)*smoothstep(.28,1.02,radius);
    c+=(hash21(floor(pos*2.))-0.5)*0.011;
    return half4(half3(saturate(c)),1.h);
}
[[ stitchable ]] float2 aksaraWater(float2 pos, float t,float scale) {
    float f=sin(pos.y*0.37+t*1.8+sin(pos.x*.026-t));
    return pos+float2(f*4.+2.*sin(pos.y*.8+t),sin(pos.x*.03+t)*1.2)*scale;
}

// Stage light travels over the lettering. Keep alpha untouched so it
// remains legible at the thinnest edges of the type.
[[ stitchable ]] half4 aksaraInk(float2 pos, half4 color, float4 motion,half4 pigment) {
    float x=(pos.x+.47*pos.y)/max(1.,motion.x);
    float phase=motion.y*.92+x*3.7;
    float focus=pow(.5+.5*cos(phase),5.)*motion.z;
    float edge=pow(.5+.5*cos(phase-.68),12.)*motion.z;
    half3 lit=mix(color.rgb,color.a*pigment.rgb,half(focus*.42));
    lit*=half(1.-edge*.19*motion.w);
    return half4(lit,color.a);
}
