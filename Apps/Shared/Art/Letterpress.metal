#include <metal_stdlib>
using namespace metal;

// All coordinates share a focal plane measured in units of the shorter edge.
struct Letter {float4 rect,atlas,rhythm,pivot,clearance,phrase;};
struct ScoreTime {
    float4 screen;    // w, h, pixel density, room
    float4 timing;    // relative cue time, duration, opening, release
    float4 behavior;  // gesture, response, fast, reprise
    float4 paint,accent,light;
    float4 camera;    // time, section, handoff, seed
    float4 rhythm;    // accent strength, motif, settled pose, pace
    float4 focus;     // emphasis center, breadth, smallest type size
    float4 joins;
    float4 fold;      // common optical centre, signed seconds to joint, passage
};
struct Ink {
    float4 position [[position]];
    float2 uv;
    float4 dye;
    float4 ink;
    float2 low,high;
};
static float noise1(float n) {
    n=fract(n*.1031);
    n*=n+33.33;
    n*=n+n;
    return fract(n);
}
static float2 rotate2(float2 p,float a){
    float c=cos(a),s=sin(a);
    return float2(c*p.x-s*p.y,s*p.x+c*p.y);
}
static float4 project(float2 p,float z,float2 extent){
    return float4(2.*p/extent*float2(1,-1),0.,1.-z*.42);
}
static float impulse(float x){return exp(-x*x);}

// The last strokes of one phrase and first strokes of the next land on the
// same moving crease. Both glyph mesh and reflected light use this geometry.
// It is parameterised by the song clock, so seeking through a join is reversible.
static float2 crease(float t,constant ScoreTime& s) {
    float x=2.*t-1.;
    float span=min(.34*s.screen.x,.554);
    float phase=s.camera.x*.93 + .17*s.camera.w;
    float2 centre=clamp(s.fold.xy*float2(.62,.53),float2(-.092,-.134),float2(.092,.104));
    float2 p=float2(x*span,0.);
    int location=(int(s.joins.w)>>12)-1;
    int scene=location<0 ? -1 : location/6;
    switch(int(s.fold.w)) {
        case 1: // an edge turning in perspective
            p.y=x*(.054+.056*sin(phase))-.043*(1.-x*x);
            break;
        case 2: // a calligrapher's diagonal stroke
            p.x*=.93; p.y=-x*.128+.071*sin(x*3.+phase);
            break;
        case 3: // a waterline
            p.y=.059*sin(x*3.53+phase)+.035*cos(x*2.1-phase);
            break;
        case 4: // a receding ellipse
            p=float2(.672*span*cos(t*6.283+phase),.135*sin(t*6.283+phase));
            p=rotate2(p,.32*sin(phase*.63));
            break;
        case 5: // Two leaves of a folded sheet turning into the light.
            if(location==20) {
                // A shallow cantilever follows the line of the open piano.
                // The last and first strokes pivot at the same brass hinge.
                float travel=.076*sin(phase*.61);
                p.y=(x+.64)*(.043+travel)-.052*(1.-x*x);
                p.x+=.054*(1.-x*x)*cos(phase*.61);
            } else if(location==39 || scene==4) {
                p.y=.145*abs(x)-.061+.056*x*cos(phase);
            } else if(scene==0 || scene==7) {
                p.y=.044*sin(5.4*x-phase)+.017*cos(8.3*x+phase*.7);
                p.x+=.055*sin(phase)*(1.-x*x);
            } else if(scene==9 || scene==2) {
                p.y=.058-.177*x*x+.044*x*cos(phase);
                p.x+=.08*cos(phase)*(1.-x*x);
            } else if(scene==1 || scene==8) {
                p.y=.052*sin(.42*phase+x)+.04*tanh(8.*x);
                p.x*=.89;
            } else {
                p.y=.12*sqrt(x*x+.02)-.066+.092*x*cos(phase)+.044*sin(phase+4.2*x);
            }
            break;
        default: p.y=.027*cos(x*3.+phase)+.058*x;
    }
    return centre+p;
}

vertex Ink letterVertex(uint vid [[vertex_id]],uint id [[instance_id]],
                        const device Letter* letters [[buffer(0)]],
                        constant ScoreTime& s [[buffer(1)]]) {
    // Small curved strips keep the letter's body continuous as the sheet folds.
    constexpr float2 corners[]={float2(0,0),float2(0,1),float2(1,0),
                               float2(1,0),float2(0,1),float2(1,1)};
    Letter a=letters[id];
    uint cell=vid/6;
    float2 unit=(float2(cell%6,cell/6)+corners[vid%6])/float2(6,2);
    float2 offset=(unit-.5)*a.rect.zw;
    float2 center=a.rect.xy;
    float u=a.rhythm.x, word=a.rhythm.y, hero=step(.5,a.rhythm.z), key=a.rhythm.w;
    float t=s.timing.x, dur=s.timing.y, life=saturate(t/dur), gate=s.screen.w;
    float fast=s.behavior.z, energy=s.behavior.y;
    int path=int(s.behavior.x);
    float across=u*.39+word*.61;
    float returnTrip=step(1.5,s.behavior.w);
    float signedSide=fract(key*.484)>.5 ? 1.:-1.;
    signedSide*=mix(1.,-1.,returnTrip);
    float delay=(.4*across+.10*sin(across*3.14))*(1.-fast);
    if(a.rhythm.z<-.5)delay*=.16;
    float arrival=saturate((t/s.timing.z-delay)/(1.-delay*.88));
    float appear=1.-powr(1.-arrival,3.);
    float loss=smoothstep(0.,1.,(t-dur+s.timing.w)/s.timing.w);
    float leave=smoothstep(.04+hero*.24,.98,loss);
    float breath=sin(life*M_PI_F);
    float beat=s.rhythm.x;
    float wing=sin((life*1.52-u*.62)*M_PI_F)*breath;
    bool held=s.rhythm.z>.5;
    bool eastern=(int(s.joins.w)&8)!=0;
    bool folded=(int(s.joins.w)&4)!=0;
    int location=(int(s.joins.w)>>12)-1;
    bool world=location>=0;
    int family=location/6;
    bool orbit=location==39 || family==4;
    bool tide=world && (family==0 || family==7);
    bool sceneGlass=family==8 || location==7;
    float accentLine=step(.5,s.behavior.w);
    float force=held ? 0. : (world ? 1.:gate)*(1.-.80*fast)*(eastern ? .79:1.);
    if(held){appear=1.;leave=0.;}
    float drift=(life-.5)*force;
    float wave=6.283*(u*.62-life*.48)+key*1.92;
    float inFlight=(1.-appear)*force;
    // Dial back the sweep in portrait, retaining the depth change.
    float lateral=smoothstep(.94,1.65,s.screen.x);
    float outFlight=leave*force;
    float focus=impulse((life-.25-.48*across)*5.8);
    if(a.pivot.z>=0.) {
        // Timed words take their emphasis directly from the supplied recording.
        float length=max(.055,a.pivot.w-a.pivot.z);
        focus=smoothstep(-.09,.045,t-a.pivot.z)*(1.-smoothstep(.64*length,length+.09,t-a.pivot.z));
    }
    int incoming=int(s.joins.x), outgoing=int(s.joins.y);
    float entry=saturate(t/s.timing.z);
    float departure=saturate((t-dur+s.timing.w)/s.timing.w);
    // Movement belongs to the material as well as to the seam. Preserve
    // some of the plan's approach between cuts on a continuous line.
    if(incoming!=7) inFlight*=fast>.5 ? 0. : ((int(s.joins.w)&1)!=0 ? .17:.39);
    if(outgoing!=7) outFlight*=fast>.5 ? 0. : ((int(s.joins.w)&2)!=0 ? .16:.33);
    float rotation=0., yaw=0.,pitch=0., z=0.;
    float2 shift=float2(0.);
    float2 local=center-a.pivot.xy;
    float ribbon=0.;
    float fan=2.*u-1.;
    switch(path) {
        case 0: // Suspension: pull the words apart, then catch them on a single plane.
            shift=float2(fan*.134, .105*cos(word*8.+key))*inFlight;
            shift.y+=.032*sin(wave)*force;
            z=sin(wave)*.34*inFlight+.06*drift;
            shift.y-=.078*outFlight;
            break;
        case 1: // Tide. A travelling crest changes the tangent of the baseline.
            ribbon=.047*force;
            shift.y+=ribbon*sin(wave)+.14*inFlight-.084*outFlight;
            shift.x+=.047*cos(wave)*inFlight;
            rotation=.093*cos(wave)*force;
            pitch=1.21*inFlight;
            break;
        case 2: // Current of rising letters.
            shift=float2(-.19*signedSide,.17+.07*fan)*inFlight;
            shift.y+=.042*fan*drift-.12*outFlight;
            rotation=signedSide*(inFlight*.46-.091*drift);
            z=-.53*inFlight;
            break;
        case 3: // Parallel shutters, each word entering on its own rail.
            shift.x = signedSide*(.23*inFlight-.11*outFlight);
            shift.y = -.028*drift*(word-.5);
            yaw=1.47*inFlight*signedSide;
            z=drift*.08;
            break;
        case 4: // Concertina. Keep each local hinge on the glyph, not the screen.
            yaw=(1.35*inFlight-.72*outFlight)*(id%2==0 ? -1.:1.);
            shift.x=local.x*(-.44*inFlight+.08*drift);
            shift.y=.034*sin(wave)*force;
            pitch=.33*outFlight;
            break;
        case 5: // Rain falling in a shallow depth field.
            shift.y=(-.24+.09*sin(key+word*31.))*inFlight+.031*drift+.11*outFlight;
            rotation=.39*sin(wave)*inFlight;
            z=.47*inFlight-.18*outFlight;
            break;
        case 6: // A phrase hangs on the rim of a rotating disc.
            rotation=fan*(.18*force+.56*inFlight)*signedSide;
            shift.y=signedSide*fan*fan*(.064*force+.18*inFlight);
            shift.x=fan*.063*drift;
            pitch=1.19*inFlight;
            z=-.64*inFlight+.06*force*sin(wave);
            break;
        default: // Focus pull, with the supporting words entering from farther back.
            z=(-.84+.28*hero)*inFlight+.16*outFlight;
            shift=local*(.41*inFlight+.067*drift);
            shift.y=.026*sin(wave)*force;
            yaw=-signedSide*.85*inFlight;
            break;
    }
    float accent=focus*(.65+.35*hero);
    float height=(.008+.011*energy)*force;
    float wind=sin(6.283*(life-.32*u)+key*.45);
    float pulse=beat*(.38+.62*hero)*force;
    // Within a held lyric a travelling focal plane changes letter spacing,
    // moves the line toward the viewer and lifts the accented word.
    float flex=(.015*wing+.024*accent+.007*pulse)*force;
    shift.x+=local.x*flex + fan*(.017*wing+.012*drift)*force;
    shift.x*=.52+.48*lateral;
    shift.y+=height*(wind*.84-1.24*accent-.24*pulse);
    // On dense rows a broad curve can cross a second baseline.
    float rowGuard=mix(.38,1.,smoothstep(.052,.155,s.focus.w));
    bool stacked=(int(s.joins.w)&2048)!=0;
    shift.y*=rowGuard*(stacked ? .53:1.);
    rotation+=.024*wing*force;
    z+=force*(.054*wing+.044*accent+.012*pulse);
    yaw+=force*breath*.19*sin(wave+life*3.3);
    float push=force*(.062*focus+.026*breath*hero+.022*pulse);
    float stroke=1.+push-.08*inFlight;
    // Depth changes the ink's projected size. A point cloud carries the rest of
    // the motion so the main lyric remains steady enough to read at a distance.
    float2 q=offset*stroke;
    float opacity=1.;
    // Select the next gesture while both ends are at rest. On short lines
    // the staggered turn and fold start before the main release envelope.
    bool closing=life>=.5;
    int action=closing ? outgoing:incoming;
    float progress=closing ? 1.-departure:entry;
    // Only the seam reverses. The phrase stays on its original side of the set.
    float phraseSide=s.joins.z;
    float side=closing ? -phraseSide:phraseSide;
    float sequence=closing ? 1.-across:across;
    float amount=1.-smoothstep(0.,1.,saturate((progress-.20*sequence)/.78));
    float direction=closing ? -1.:1.;
    bool joined=(int(s.joins.w)&(closing ? 2:1))!=0;
    // Both cues cross the SAME moving plane at a joined edge. At t=0 the
    // lead is already legible. The next glyph never arrives ahead of its cue.
    if(held || fast>.5) { action=0; progress=1.; amount=0.; }
    if(joined && action!=7) {
      // Keep the leading edge readable, but allow the trailing edge to
      // turn far enough to perceive a physical handoff at sofa distance.
      float edge=mix(.29,.609,1.-sequence);
      progress=mix(edge,1.,progress);
      amount=1.-smoothstep(0.,1.,saturate((progress-.14*sequence)/.78));
    }
    float weight=(.32+.68*gate)*(1.-.74*fast)*mix(.43,1.,lateral);
    if(action==7) {
      opacity=closing ? 1.-smoothstep(.07,1.,leave):smoothstep(.002,.51,arrival);
    } else if(action==1) {
      pitch+=direction*1.570796*amount;
      shift.y+=direction*(1.-cos(1.57*amount))*.47*a.rect.w;
      z-=.21*amount;
      opacity=1.-smoothstep(.94,1.,amount);
    } else if(action==2) {
      float edge=smoothstep(sequence*.46,sequence*.46+.36,progress);
      opacity=edge;
      shift.x+=side*(1.-edge)*.145*weight;
      rotation+=(1.-edge)*side*.06;
      focus+=edge*(1.-edge);
    } else if(action==3) {
      shift.y+=direction*amount*(.12+.17*hero)*weight;
      rotation+=.22*fan*amount;
      z-=.43*amount;
      opacity=1.-smoothstep(.37,1.,amount);
    } else if(action==4) {
      z+=amount*(hero>.5 ? .5:-.94)*weight;
      yaw+=side*amount*(hero>.5 ? -.56:.84);
      opacity=1.-smoothstep(.18,1.,amount);
    } else if(action==5) {
      // Move the row as a single piece. Opposite per-word offsets made
      // adjacent words cross as the split opened on a multi-line phrase.
      float rail=a.phrase.z<.27 ? -side:side;
      float hinge=joined ? .16:1.;
      shift.x+=rail*direction*.32*weight*amount*hinge;
      yaw+=rail*amount*(joined ? .53 : 1.37);
      opacity=1.-smoothstep(.62,1.,amount);
    } else if(action==6) {
      float f=smoothstep(.04,.82,progress);
      q.x*=f;
      z+=.22*amount;
      shift.x+=local.x*(1.-f)*-.24;
      opacity=smoothstep(.04,.25,progress);
      focus+=amount*.53;
    }
    // A repeated chorus answers the original rather than repeating a cut.
    // The outgoing verse compresses into its landing point. The returning
    // phrase opens from its own margin and the stressed word settles last.
    if(!held && fast<.5 && joined && action!=7) {
        bool nextReturn=(int(s.joins.w)&1024)!=0;
        // The last word stays on its mark as earlier words turn. The new
        // line opens in the same direction, in order, without early lyrics.
        float strokeTime=closing ? dur-t:t;
        float stagger=mix(.24, .39,sequence);
        float sweep=1.-smoothstep(.0,stagger,strokeTime);
        float turn=sweep*mix(.34,.98,sequence)*(eastern ? .79:1.);
        if(action!=0) {
            float amountTurn=(action==1 || action==5) ? .47:.93;
            if(folded || action==1 || action==4 || action==6) {
                yaw+=side*direction*turn*amountTurn;
                shift.x-=local.x*turn*.17;
                z-=.19*turn;
            } else {
                rotation+=direction*turn*.084*side;
                shift.y+=direction*turn*.034;
                z-=.23*turn;
            }
            opacity=max(opacity*(1.-.36*turn),.385+.156*(1.-sequence));
            focus+=turn*(1.-turn)*1.36;
        }
        float press=nextReturn ? smoothstep(dur-.243,dur,t) : 0.;
        float release=returnTrip*(1.-smoothstep(0.,.262+.121*hero,t));
        float anchor=1.-.069*press-.115*release;
        shift+=(center-s.focus.xy)*(anchor-1.);
        shift.x+=s.joins.z*.049*release;
        shift.y+=.023*press+.025*release;
        q*=anchor;
        yaw+=s.joins.z*(.074*press-.198*release);
    }
    int plate=((int(s.joins.w)>>4)&63)-1;
    if(!held) {
      // Each family shares a physical constraint throughout the line.
      if(plate==41 || plate==47) {
        float angle=.072*sin(.61*s.camera.x+s.camera.w)*force;
        float2 hook=float2(.26,-.21)*s.screen.xy;
        shift+=rotate2(center-hook,angle)-(center-hook);
        rotation+=angle;
      } else if(plate==7 || plate==53 || plate==29 || plate==43 || plate==28) {
        float crest=4.*center.x+1.32*s.camera.x;
        shift.y+=sin(crest)*.026*force;
        rotation+=.048*cos(crest)*force;
      } else if(plate==16 || plate==14 || plate==17) {
        float ray=(center.x-.23*s.screen.x)*6.+s.camera.x*.73;
        yaw+=.21*force*cos(ray);
        shift.y+=.018*sin(ray)*force;
      } else if(plate==2 || plate==0 || plate==3 || plate==4 || plate==18) {
        float orbit=.071*sin(s.camera.x*.52)*force;
        shift+=rotate2(center,orbit)-center;
        rotation+=orbit;
      } else if(plate==32 || plate==10 || plate==34) {
        shift.x+=force*(.085*(.5-life)+.006*sin(t*3.));
        yaw+=.12*force*sin(2.8*center.x+t*.63);
      }
    }
    if(folded && !held) {
      // The paper radiates from the brass pin in the lower right of the print.
      float2 pin=s.screen.xy*(s.screen.x>=s.screen.y ? float2(.384,.34):float2(.32,.41));
      float2 ray=center-pin;
      float arc=sin(life*M_PI_F)*(.012+.057*accentLine)*force;
      shift+=rotate2(ray,arc)-ray;
      rotation+=arc;
      if(!eastern) shift.y+=.038*accentLine*fan*fan*force;
    }
    // Gallery follows the same sung groups with a shallow shift in focus.
    // Each row moves about its own baseline, leaving the layout intact.
    if(!world && !held && fast<.5 && (a.phrase.z>.001 || a.phrase.w<.999)) {
        float enter=a.phrase.z<=.001 ? 1.:smoothstep(a.phrase.z-.19,a.phrase.z+.04,life);
        float exit=a.phrase.w>=.999 ? 1.:1.-smoothstep(a.phrase.w-.064,a.phrase.w+.21,life);
        float distance=(1.-enter*exit)*force;
        float ratio=1.-distance*.152;
        shift+=(center-a.phrase.xy)*(ratio-1.);
        q*=ratio;
        z-=distance*.172;
        shift.x+=distance*(.028-.062*a.phrase.z);
        opacity*=1.-distance*.17;
    }
    // Track an entire clause on one camera rail. Move and scale around its
    // own optical centre to keep counters and kerning intact. Neighbouring
    // clauses hold in the scene, so every word remains available on a seek.
    float exposure=1., highlight=0.;
    if(world && !held) {
        float breathTime=min(t,dur-t);
        float ramp=smoothstep(0.,min(.52,dur*.21),max(0.,breathTime));
        float turn=sin(life*3.141592);
        float baseTime=s.camera.x*.59+key*.21;
        float2 centre=a.phrase.xy;
        bool multi=a.phrase.z>.001 || a.phrase.w<.999;
        float before=a.phrase.z<=.001 ? 1.:smoothstep(a.phrase.z-.206,a.phrase.z+.021,life);
        float after=a.phrase.w>=.999 ? 1.:1.-smoothstep(a.phrase.w-.045,a.phrase.w+.21,life);
        float now=multi ? before*after : 1.;
        float far=(1.-now)*(1.-fast);
        float2 base=center-centre;
        float read=1.-.29*far;
        shift+=(read-1.)*base;
        q*=read;
        float lateralMove=sin((life-.5)*2.37);
        float parallax=sin(baseTime)*.031 + lateralMove*.064;
        float driftFactor=(eastern ? .64 : 1.)*(.46+.54*lateral);
        float groupAngle=0.;
        if(orbit) {
            // A star chart turns about its pole. The writing crosses its
            // meridian at a shallow angle, then swings away in depth.
            groupAngle=(.092*lateralMove+.027*sin(baseTime))*driftFactor;
            shift+=float2(.112*lateralMove*driftFactor,-.054*turn+.012*cos(baseTime));
            shift.y+=.073*base.x*base.x;
            yaw+=.49*base.x*force;
            z+=.135*turn-.18*far;
        } else if(tide) {
            float current=baseTime+centre.y*1.32+4.13*center.x;
            float swell=family==7 ? .046:.034;
            shift.y+=swell*sin(current)+.023*sin(baseTime*1.43);
            shift.x+=.064*cos(baseTime*.78)+.098*lateralMove*driftFactor;
            groupAngle=.044*cos(current)+.032*turn;
            pitch+=.24*sin(current);
            z+=.096*sin(baseTime)-.22*far;
        } else if(sceneGlass) {
            // The passenger's near window and the scenery move at different rates.
            shift+=float2(-.098*lateralMove+.03*sin(baseTime),.019*sin(1.4*baseTime));
            yaw+=.19*centre.x+.17*lateralMove;
            z-=.232*far;
        } else if(family==1 || family==3 || location==35 || location==37) {
            // Marquees, cloth and cable cars stay fastened to their support.
            shift.x+=.046*turn*phraseSide;
            shift.y+=.028*lateralMove;
            z+=.11*turn-.12*far;
            pitch+=.14*(1.-turn);
        } else {
            groupAngle=.065*cos(baseTime);
            shift+=float2(parallax,.055*lateralMove+.024*cos(baseTime));
            z+=.092*turn-.15*far;
        }
        shift+=rotate2(base,groupAngle)-base;
        rotation+=groupAngle;
        shift.x+=.04*far*phraseSide;
        // Pull focus from the whole first clause to the second, independent
        // of the per-glyph glint. Still frames and rapid lines stay equally lit.
        exposure=mix(1.,.72,far);
        highlight=max(ramp*now*.41,focus)*(.72+.28*turn);
        opacity*=1.-.13*far;
        if(fast>.5) {shift*=.27;rotation*=.27;z*=.27;}
    }
    // Attenuate motion toward the physical bezel as a group. Never flatten
    // the contours of individual letters against a hard clipping boundary.
    float edgeGuard=smoothstep(.015,.18,.50-abs(a.pivot.x)/s.screen.x);
    shift.x*=mix(.38,1.,edgeGuard)*mix(.57,1.,lateral);
    z=min(z,mix(.072,.29,lateral)*mix(.39,1.,edgeGuard));
    // Limit translation by the whole phrase's margin. Ease into the limit,
    // leaving space for the perspective and rotation of the letter itself.
    float2 margin=max(float2(.006),select(a.clearance.xy,a.clearance.zw,shift>0.));
    float2 free=max(float2(0.),margin*.61);
    float2 extra=max(float2(0.),abs(shift)-free);
    float2 ease=margin*.34;
    shift=sign(shift)*(min(abs(shift),free)+extra*ease/(extra+ease));
    float depthLimit=min(min(a.clearance.x,a.clearance.z)/s.screen.x,
                         min(a.clearance.y,a.clearance.w)/s.screen.y);
    z=min(z,.048+max(depthLimit,0.)*.83);
    z+=sin(yaw)*q.x+sin(pitch)*q.y;
    q.x*=cos(yaw);q.y*=cos(pitch);
    q.y+=q.x*q.x*sin(wave)*inFlight*.66;
    float2 xy=center+shift+rotate2(q,rotation);
    if(s.fold.w>0. && !held && fast<.5) {
        // Roll across the word, with a shorter route for the opening word.
        // Neither lyric is rendered a frame outside its actual time interval.
        bool arriving=s.fold.z>=0.;
        float group=stacked ? mix(a.phrase.z,across,.17) : across;
        float order=arriving ? group : 1.-group;
        float lag=order*(arriving ? .077:.062);
        float distance=abs(s.fold.z);
        float duration=arriving ? .221:.203;
        float turn=1.-smoothstep(lag*.51,duration+lag,distance);
        float2 edge=crease(u,s);
        if(s.fold.w==1. || s.fold.w==3. || s.fold.w==6.) {
            // The sheet rolls edge-on. Preserve the length of each stroke
            // through the first half of the turn, then taper to a filament.
            float2 contact=float2(mix(xy.x,edge.x,turn*turn),edge.y);
            xy=mix(xy,contact,turn);
        } else {
            // Fold a line inwards by clusters. Its path stays ordered even
            // when the new and old phrases have different glyph counts.
            float2 spin=rotate2(xy-edge,(s.fold.w==4.?.225:.055)*turn*direction);
            // Maintain tracking until the last part of the depth change.
            float preserve=stacked ? turn*(1.-turn)*.61 : 0.;
            xy=edge+spin*float2(1.-turn+preserve,1.-turn);
        }
        z*=1.-turn;
        opacity*=smoothstep(lag*.51,.135+lag,distance);
        focus+=.39*turn;
    }
    float alpha=opacity;
    float shine = held ? 0. : accent + beat*.21;
    float2 plane=xy/s.screen.xy;
    float lamp=(life-.5)*1.54+.11*sin(2.*key);
    float glint=impulse((plane.x-plane.y*.42-lamp)*7.2);
    if(joined && action!=0 && action!=7 && !held) {
      float boundary=closing ? t-dur:t;
      float carrier=impulse((plane.x-1.55*side*boundary)*8.);
      glint+=carrier*impulse(boundary*4.2);
    }
    float shade=sin(plane.y*7.+plane.x*4.+life*3.6+key);
    
    float3 tint=mix(s.paint.rgb,s.accent.rgb,hero*(.72+.23*focus)+.12*focus*(1.-hero));
    if(eastern && accentLine>.5) tint=mix(tint,s.accent.rgb,.31+.17*sin(word*3.14));
    float3 lit=s.paint.w>.5 ? mix(tint,float3(1.),shine*.28):tint;
    float temper=force*(.16+.07*hero);
    lit*=1.-temper*(.65-.35*shade-.30*accent);
    float rake=(.5-.5*shade);
    lit=mix(lit,s.light.rgb,force*(.095+.12*hero)*rake);
    // Peripheral reflection is keyed by the paper, leaving the reading
    // edge at full contrast. An entire verse shares the same material.
    if(plate>=0 && s.paint.w>.5) {
      float wash=.5+.5*sin(plane.y*8.-plane.x*3.+s.camera.x*.73);
      float bounce=(.075+.18*hero+.055*accentLine)*wash*(.46+.54*force);
      lit=mix(lit,s.accent.rgb,bounce);
    }
    if(world) {
        float3 cool=orbit ? float3(.58,.818,1.) : tide ? float3(.75,.904,.961) : mix(s.light.rgb,s.paint.rgb,.51);
        float3 warm=orbit ? float3(1.,.809,.544) : mix(s.accent.rgb,s.paint.rgb,.37);
        float3 medium=mix(cool,warm,saturate(.125+.51*hero+.273*focus+.162*sin(life*4.+word*2.)));
        lit=mix(lit,medium,.39)*exposure;
        if(hero>.5) {
            float3 chroma=max(s.accent.rgb,float3(.37,.34,.32));
            chroma*=max(1.,.965/max(chroma.r,max(chroma.g,chroma.b)));
            lit=mix(lit,chroma*exposure,.41+.218*highlight);
        }
        lit+=mix(s.light.rgb,float3(1.),.39)*(.164*highlight+.074*beat);
    }
    lit*=.91+.09*cos(yaw)*cos(pitch);
    Ink out;
    out.position=project(xy,z,s.screen.xy);
    out.uv=a.atlas.xy+unit*a.atlas.zw;
    out.low=a.atlas.xy;out.high=out.low+a.atlas.zw;
    out.dye=float4(lit,alpha);
    out.ink=float4(shine,force*glint,yaw,pitch);
    return out;
}
fragment half4 letterFragment(Ink v [[stage_in]],texture2d<half> sheet [[texture(0)]],
                              constant ScoreTime& s [[buffer(1)]]) {
    constexpr sampler bilinear(filter::linear,address::clamp_to_edge);
    float2 uv=v.uv;
    half fill=sheet.sample(bilinear,uv).r;
    float2 px=1./float2(sheet.get_width(),sheet.get_height());
    // Estimate the rounded edge normal from the ink mask, then light the bevel
    // and the face separately, using the same travelling source as the shadow.
    float2 dx=float2(1.75*px.x,0.),dy=float2(0.,1.75*px.y);
    float2 lo=v.low+px, hi=v.high-px;
    float gx=sheet.sample(bilinear,clamp(uv+dx,lo,hi)).r-sheet.sample(bilinear,clamp(uv-dx,lo,hi)).r;
    float gy=sheet.sample(bilinear,clamp(uv+dy,lo,hi)).r-sheet.sample(bilinear,clamp(uv-dy,lo,hi)).r;
    float3 normal=normalize(float3(-gx+sin(v.ink.z)*.34,-gy+sin(v.ink.w)*.34,.85));
    float3 source=normalize(float3(sin(s.camera.x*.85+s.camera.w)*.8,-.87,1.25));
    float ndl=saturate(dot(normal,source));
    float3 halfway=normalize(source+float3(0,0,1));
    float spec=powr(saturate(dot(halfway,normal)),18.);
    float3 color=v.dye.rgb*(.76+.29*ndl);
    // Tactile pigment instead of a shared white glow. The smaller fractal
    // details are fixed to the ink; the broad light moves with the scene.
    int material=((int(s.joins.w)>>4)&63)-1;
    uv=v.position.xy/(s.screen.z*s.screen.xy);
    float clock=s.camera.x;
    float wear=1.;
    float shine=0.;
    if(material==20 || material==16 || material==14) {
        float2 pin = material==20 ? (s.screen.x>=s.screen.y ? float2(.884,.84):float2(.82,.91)) : float2(.79,.14);
        float angle=atan2(uv.y-pin.y,uv.x-pin.x);
        float rib=.5+.5*cos(81.*angle+.37*clock);
        wear=.91+.09*rib;
        shine=.18*powr(rib,6.)*(.52+.48*sin(6.*angle+clock*.71));
    } else if(material==7 || material==0 || material==53 || material==43 || material==29) {
        float crest=sin(uv.x*17.+clock*.79);
        float ripple=uv.y*46.+crest*1.9+sin(21.*uv.x-clock*.4);
        wear=.94+.06*sin(ripple+clock*.85);
        shine=.19*impulse(3.*sin(ripple*.65))*(.64+.36*crest);
    } else if(material==32 || material==34 || material==35 || material==10) {
        float beam=.5+.5*cos(uv.x*13.-uv.y*4.+clock*.66);
        wear=.92+.08*beam;
        shine=.20*powr(beam,7.);
    } else if(material==21 || material==22 || material==23 || material==40) {
        float grain=noise1(dot(floor(v.uv*2048.),float2(113.17,17.13)));
        wear=.88+.12*grain;
    }
    color*=mix(1.,wear,s.screen.w);
    color+=s.light.rgb*shine*s.screen.w*(s.paint.w>.5 ? 1.:.24);
    float flash=(.057*spec+.157*v.ink.y+.032*v.ink.x)*s.screen.w;
    color+=flash*mix(s.light.rgb,float3(1.),.51)*(s.paint.w>.5 ? 1.:.42);
    if(s.screen.w<.5) {
        // Soft shoulder on hot highlights in Midnight, including specular glints.
        float peak=max(color.r,max(color.g,color.b));
        if(peak>.61) color*=(.61+.135*tanh((peak-.61)/.135))/peak;
    }
    half a=fill*half(v.dye.a);
    return half4(half3(color)*a,a);
}

struct Mist {
    float4 position [[position]];
    float radius [[point_size]];
    half4 color;
};

vertex Mist constellationVertex(uint id [[vertex_id]],
                         const device float4* old [[buffer(0)]],
                         const device float4* next [[buffer(1)]],
                         constant ScoreTime& s [[buffer(2)]]){
    // Fly samples of the departing glyphs to real points in the next phrase.
    float r=noise1(float(id)+s.camera.w);
    float k=noise1(float(id)*1.232+29.12);
    float j=noise1(float(id)*.674+7.2);
    float clock=s.camera.z;
    float4 a=old[id],b=next[id];
    float start=.075*r+.24*a.z;
    float end=.68+.20*b.z+.12*k;
    float raw=saturate((clock-start)/(end-start));
    float t=raw*raw*(3.-2.*raw);
    float volume=sin(t*M_PI_F);
    float sign=fract(s.camera.w*.164)>.5 ? 1.:-1.;
    float3 p=mix(float3(a.xy,0),float3(b.xy,0),t);
    float2 home=p.xy;
    float strand=float(id%23)/23.;
    float lane=floor(k*6.)/6.;
    float theta=lane*6.283+raw*3.18+.46*r;
    float breadth=(.155+.29*s.behavior.y)*s.screen.w;
    float3 deviation=float3(0);
    switch(int(s.behavior.x)){
        case 1:deviation=float3(.33*sin(theta*2.),.36*sin(t*6.+p.x*8.+lane*3.)+r*.18,.63*cos(theta));break;
        case 2:deviation=float3(.42*sign*(j-.4),-.26-.63*r,j-.5);break;
        case 3:deviation=float3((.34+r)*sign,.1*(j-.5),.44*k);break;
        case 4:deviation=float3((j-.5)*.7,(lane-.5)*1.3,.53*sin(theta));break;
        case 5:deviation=float3((r-.5)*.19,.16+.74*k,j-.42);break;
        case 6:deviation=float3(.64*cos(theta),.49*sin(theta),k-.43);break;
        default:deviation=float3(.48*sin(theta),.57*cos(theta+k*3.),r-.5);break;
    }
    // Coherent strands leave the outlines, with a few outlying points.
    p+=deviation*volume*breadth;
    // Each kind of transition has a different spatial destination at its apex.
    // Preserve the ordered correspondence along the line, even in the vortex.
    float f=volume*volume;
    float order=float(id)/16384.;
    float turn=(order+.13*strand)*6.283;
    switch(int(s.behavior.x)) {
        case 0: // suspended columns of fine dust
            p.y+=f*.153*cos(order*9.+strand*1.5);
            break;
        case 1: // ribbons crossing the horizon
            p.y=mix(p.y,.16*sin(turn*1.45+raw*3.5)+.12*(strand-.5),f*.92);
            break;
        case 2: // a flock leaving a single vanishing point
            p.xy=mix(p.xy,float2((order-.5)*.46*sign,-.17+abs(order-.5)*.36+strand*.08),f*.78);
            break;
        case 3: // fast horizontal glissando
            p.y=mix(p.y,(floor(strand*7.)-3.)*.065,f*.96);
            break;
        case 4: // an accordion-folded fan
            p.y=mix(p.y,abs(fract(order*4.+t*.5)-.5)*.58-.21+strand*.11,f*.92);
            break;
        case 5: // long rain
            p.x=mix(p.x,round(home.x*26.)/26.,f*.85);
            break;
        case 6: // a three-dimensional ring
            p.xy=mix(p.xy,float2(.41*cos(turn+raw*2.),.21*sin(turn+raw*2.)+strand*.12-.06),f*.94);
            break;
        default:
            p.xy=mix(p.xy,rotate2(home*(.45+.62*strand),sign*volume*1.6),f*.94);
            break;
    }
    p+=float3(r-.5,j-.5,k-.5)*(.044+.18*j*j*j)*volume;
    p.z+=volume*(k-.46)*.98;
    float size=s.screen.z*.0019*(.5+1.35*r);
    float alpha=sin(raw*M_PI_F)*(.38+.46*r)*s.screen.w;
    float3 tint=mix(s.light.rgb,s.paint.rgb,r);
    tint=mix(tint,s.accent.rgb,.45*max(a.w,b.w));
    Mist out;
    out.position=project(p.xy,p.z,s.screen.xy);
    out.radius=clamp(size*(1.+volume*max(0.,p.z)*3.),1.,13.);
    out.color=half4(half3(tint),half(max(0.,alpha)));
    return out;
}
fragment half4 constellationFragment(Mist v [[stage_in]],float2 point [[point_coord]]){
    float2 p=2.*point-1.;
    half a=v.color.a*half(exp(-dot(p,p)*2.65));
    return half4(v.color.rgb*a,a);
}

fragment half4 silhouetteFragment(Ink v [[stage_in]], texture2d<half> sheet [[texture(0)]]) {
    constexpr sampler samp(filter::linear,address::clamp_to_edge);
    half a=sheet.sample(samp,v.uv).r*half(v.dye.a);
    return half4(a);
}
struct Plane { float4 position [[position]]; float2 uv; };
vertex Plane planeVertex(uint id [[vertex_id]]){
    float2 uv=float2((id<<1)&2,id&2);
    return {float4(uv*float2(2,-2)+float2(-1,1),0.,1.),uv};
}
static half penumbra(texture2d<half> mask,float2 uv,float2 stride){
    constexpr sampler samp(filter::linear,address::clamp_to_zero);
    half sum=.227027h*mask.sample(samp,uv).r;
    float2 d=1.384615*stride;
    sum+=.316216h*(mask.sample(samp,uv-d).r+mask.sample(samp,uv+d).r);
    d=3.230769*stride;
    sum+=.070270h*(mask.sample(samp,uv-d).r+mask.sample(samp,uv+d).r);
    return sum;
}
fragment half4 softenFragment(Plane p [[stage_in]], texture2d<half> mask [[texture(0)]]){
    return half4(penumbra(mask,p.uv,float2(1./float(mask.get_width()),0)));
}
fragment half4 verticalBloomFragment(Plane p [[stage_in]], texture2d<half> mask [[texture(0)]]){
    return half4(penumbra(mask,p.uv,float2(0,1.56/float(mask.get_height()))));
}
fragment half4 lampFragment(Plane p [[stage_in]], texture2d<half> mask [[texture(0)]],
                              constant ScoreTime& s [[buffer(1)]]){
    float swing=sin(s.camera.x*.85+s.camera.w);
    int plate=((int(s.joins.w)>>4)&63)-1;
    float size=.005+.003*s.screen.w+.002*s.rhythm.x;
    float2 offset=float2(-swing*.84,1.)*size/s.screen.xy;
    float2 vertical=float2(0,1./float(mask.get_height()));
    half cast=penumbra(mask,p.uv-offset,vertical);
    half contact=penumbra(mask,p.uv-offset*.28,vertical*.64);
    half gleam=penumbra(mask,p.uv+offset*.41,vertical*1.55);
    half a=saturate(cast*.42h+contact*.40h)*(s.paint.w>.5 ? 1.h:.24h);
    half glow=gleam*half(.17+.18*s.rhythm.x)*half(s.paint.w);
    half3 dark=half3(s.paint.rgb)*.05h;
    half4 base=half4(dark*a+half3(s.accent.rgb)*glow*(1.h-a),a+glow*(1.h-a));
    constexpr sampler soft(filter::linear,address::clamp_to_zero);
    float t=s.camera.x;
    float2 xy=p.uv;
    float reflection=0.;
    float3 dye=mix(s.light.rgb,s.accent.rgb,.36);
    if(plate==7 || plate==0 || plate==53 || plate==29 || plate==43) {
        // Reflect only this frame's type. Diverging ripples lengthen with depth.
        float d=xy.y-(plate==7 ? .644:.683);
        if(d>0.) {
            float ripple=sin(340.*d+sin(xy.x*29.+t)*4.+t*1.6)+.54*cos(630.*d-t*.92);
            float slope=sin(130.*d+t*1.3+xy.x*16.);
            float2 src=float2(xy.x+(.008+.046*d)*ripple,.569-d*1.01+.024*slope+.013*ripple);
            reflection=float(mask.sample(soft,src).r)*(.23+.10*ripple)*exp(-3.1*d)*smoothstep(0.,.04,d);
        }
    } else if(plate==20 || plate==16 || plate==14) {
        // Words cast shadows onto the next pleat or light shaft.
        float2 origin=plate==20 ? (s.screen.x>=s.screen.y ? float2(.884,.84):float2(.82,.91)) : float2(.79,.14);
        float2 ray=xy-origin;
        float fold=.5+.5*sin(81.*atan2(ray.y,ray.x)+t*.37);
        float reach=.039+.015*fold+.043*s.camera.y;
        float2 src=xy+ray*reach;
        reflection=float(mask.sample(soft,src).r)*(.094+.108*fold);
        dye=mix(s.accent.rgb,float3(.12,.03,.01),.57);
    } else if(plate==32 || plate==34 || plate==35 || plate==17 || plate==30) {
        float2 diff=float2(.016+.018*s.camera.y,.004*swing);
        float fringe=float(mask.sample(soft,xy+diff).r);
        float far=float(mask.sample(soft,xy-diff).r);
        dye=mix(s.light.rgb,s.accent.rgb,saturate(fringe*2.));
        reflection=(fringe+far)*.146;
    } else if(plate==21 || plate==23 || plate==22) {
        // Two offset ink passes, held in registration with the word.
        float2 src=xy+float2(.006,.009)/s.screen.xy;
        reflection=float(mask.sample(soft,src).r)*.42;
        dye=s.accent.rgb;
    }
    half r=half(saturate(reflection)*s.screen.w);
    return base+half4(half3(dye)*r,r)*(1.h-base.a);
}

// A small number of flecks drift off the actual current strokes. Each owns a
// continuous birth/death cycle in song time; never randomise at the frame rate.
vertex Mist evaporationVertex(uint id [[vertex_id]],const device float4* ink [[buffer(0)]],
                              constant ScoreTime& s [[buffer(1)]]){
    float4 a=ink[id];
    float t=s.timing.x, life=saturate(t/s.timing.y);
    float r=noise1(id*1.134+11.), k=noise1(id*.745+s.camera.w), j=noise1(id*.296+1.);
    float moment=fract(r+t*(.16+.24*k));
    float front=impulse((a.z-.5-(life-.5)*1.26)*4.35);
    float main=step(.5,a.w);
    float power=s.screen.w*smoothstep(.08,.28,life)*(1.-smoothstep(.73,.95,life));
    float2 p=a.xy;
    float angle=s.rhythm.y+2.48*moment+.82*sin(p.x*6.+s.camera.x*.78);
    float2 wind=float2(cos(angle),sin(angle))*.15;
    float sign=float(int(s.rhythm.y)%2)*2.-1.;
    float lane=float(int(s.behavior.x));
    if(lane==1.) wind=float2(sign*.22,.057*sin(7.*p.x+6.*moment));
    if(lane==2. || lane==5.) wind.y=lane==2. ? -.23:.23;
    if(lane==3.) wind=float2(sign*.31,.016*sin(p.x*10.));
    if(lane==6.) wind=float2(-p.y,p.x)*sign*.56;
    if(lane==7.) moment=1.-moment;
    float depth=(j-.36)*moment*.74;
    float spread=moment*(.17+k*k)*(.56+.64*main);
    p+=spread*(wind+float2(k-.5,j-.5)*.135);
    half alpha=half(power*(.16+.34*front+.14*main+.12*s.rhythm.x)*sin(M_PI_F*moment)*smoothstep(.68,.95,j));
    float size=s.screen.z*(.0008+.0021*k*k)*(1.+s.rhythm.x*.26);
    float3 tint=mix(s.accent.rgb,s.light.rgb,k);
    if(s.paint.w<.5) tint=mix(tint,s.paint.rgb,.72);
    return {project(p,depth,s.screen.xy),clamp(size,1.,9.),half4(half3(tint),alpha)};
}
fragment half4 evaporationFragment(Mist v [[stage_in]],float2 point [[point_coord]]){
    float2 p=2.*point-1.;
    half a=v.color.a*half(exp(-dot(p,p)*2.65));
    return half4(v.color.rgb*a,a);
}

struct ThreadOut {float4 position [[position]]; half4 dye;};
// A moving contour anchored to the featured word. The curves use the same
// perspective as the lettering, with their own depth, envelope and phase.
vertex ThreadOut threadVertex(uint id [[vertex_id]],uint strand [[instance_id]],
                               constant ScoreTime& s [[buffer(1)]]){
    float u=float(id)/195., v=float(strand)/51.-.5;
    float phase=saturate(s.timing.x/s.timing.y);
    float force=s.screen.w;
    float time=phase*3.9+s.rhythm.y*.72;
    float seed=s.camera.w*.135;
    float angle=u*6.283+time*.54;
    float x=(u-.5)*s.screen.x*1.32;
    float2 lead=s.focus.xy;
    float sign=sin(seed)>.0 ? 1.:-1.;
    float2 p=float2(x,lead.y);
    float z=.5*v;
    float a=.076;
    switch(int(s.behavior.x)){
        case 0:
            p.y+=.13*cos(x*3.+time*.57)+v*(.12+.13*sin(x*4.-time));
            p.y+=.18*sign;
            a=.045;break;
        case 1:
            p.y+=sin(x*5.+time)*(.14+v*.10)+v*.14*sin(x*8.+time)+.096;
            break;
        case 2:
            p.y+=.38*x*sign+.11*cos(6.*x+time+v)+v*x*.36;
            break;
        case 3:
            p.y+=.02*sin(x*8.+time)+v*.38+.04*sin(v*21.+time);
            p.x+=.35*v;
            break;
        case 4:
            p.xy=lead+rotate2(float2(cos(angle*2.)*.36,sin(angle)*(.18+.22*v)),.22*time+v);
            break;
        case 5:
            p.xy=lead+float2(v*1.5+.27*sin(angle+v),(.5-u)*1.3);
            a=.045;break;
        case 6:
            p.xy=lead+rotate2(float2(cos(angle)*(.34+.11*v+.27*s.focus.z),sin(angle)*(.18+.16*v)),sign*(.26+v*.32)*sin(time*.55));
            z+=sin(angle)*.45;
            break;
        default:
            p.xy=lead+rotate2(float2(.37*cos(angle),.19*sin(angle)),v*2.8+time*.5);
            break;
    }
    float life=smoothstep(.028,.29,phase)*(1.-smoothstep(.72,.98,phase));
    float flow=exp(-powr(abs((u-.5)-.36*sin(time-1.+v)) * 4.,2.));
    float opacity=a*life*(.32+.78*flow)*sin(u*M_PI_F)*force*(.65+.46*s.behavior.y+.32*s.rhythm.x);
    float3 pigment=mix(s.light.rgb,s.accent.rgb,.5+v);
    if(s.paint.w<.5) {opacity*=.64; pigment=mix(s.paint.rgb,s.accent.rgb,u);}
    return {project(p,z,s.screen.xy),half4(half3(pigment*opacity),half(opacity))};
}
fragment half4 threadFragment(ThreadOut v [[stage_in]]){ return v.dye; }

struct Connection { float4 position [[position]]; float3 pigment; float4 path; };
// A shaft of light leaves the baseline of the last sung word and touches the
// opening word of the next line. No future glyphs or bitmaps are exposed.
vertex Connection connectionVertex(uint vid [[vertex_id]],
            constant float4 * passage [[buffer(0)]],constant ScoreTime &s [[buffer(1)]]) {
    float4 ends=passage[0], state=passage[1];
    float2 a=ends.xy, b=ends.zw;
    float progress=state.x;
    int join=int(state.y), plate=int(state.w);
    float2 distance=b-a;
    float span=length(distance);
    float2 normal=span>.04 ? float2(-distance.y,distance.x)/span : float2(0,1);
    if(normal.y<0.) normal=-normal;
    float along=float(vid/2)/64.;
    float edge=(vid&1)? 1.:-1.;
    float breadth=join==6 ? .027 : join==4 ? .15 : .087;
    float2 bow=normal*(.031+min(.075,.14*span));
    if(plate==20) bow=float2(.062,-.104);
    if(join==1) bow*=-.7;
    float2 p=mix(a,b,along)+4.*along*(1.-along)*bow;
    p.y+=.017;
    if(plate==7 || plate==53 || join==3) p.y+=sin(13.*along+progress*2.)*.014;
    // The old underline lifts into the new baseline, becoming the actual
    // edge of the lettering at the instant where neither text can be shown.
    float meet=1.-smoothstep(.024,.321,abs(s.fold.z));
    float2 start=crease(along,s);
    float2 vector=crease(along+.003,s)-start;
    float2 tangent=vector/max(.00001,length(vector));
    float2 crossSection=float2(-tangent.y,tangent.x);
    float width=join==1 ? .042 : join==2 ? .047 : join==4 ? .026 : join==5 ? .036 : .032;
    float taper=.22+.78*sin(along*M_PI_F);
    float2 coord=mix(p+normal*edge*breadth,start+crossSection*edge*width*taper,meet);
    float amount=sin(M_PI_F*progress)*state.z*s.screen.w*(s.paint.w>.5 ? 1.:.59);
    float travel=mix(progress,smoothstep(0.,1.,progress),.38);
    float3 ink=mix(s.light.rgb,s.accent.rgb,along);
    Connection v;
    v.position=project(coord,0.,s.screen.xy);
    v.pigment=mix(ink,s.paint.rgb,.23);
    v.path=float4(edge,along-travel,mix(amount,.94*s.screen.w,meet),meet);
    return v;
}
fragment half4 connectionFragment(Connection v [[stage_in]]){
    float x=v.path.y, y=v.path.x;
    float meet=v.path.w;
    float beam=exp(-x*x*32.);
    float halo=exp(-y*y*5.-x*x*13.)*(.24+.172*meet);
    float edge=exp(-y*y*108.)*(.164+.755*meet)*(.4+.6*beam);
    float glint=exp(-y*y*49.-x*x*231.)*.412;
    float a=saturate((halo+edge+glint)*v.path.z);
    return half4(half3(v.pigment*a),half(a));
}
