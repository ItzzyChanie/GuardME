package dev.guardme.replay;

import android.app.*;
import android.os.*;
import android.content.Intent;
import android.hardware.*;
import java.lang.reflect.*;
import java.util.*;
import java.util.concurrent.*;
import static android.os.SystemClock.*;

// Same-signed Android instrumentation for the pinned 6D.4/5 APK only.
// No activity, receiver, provider, service, external data or configurable samples.
public final class Replay extends Instrumentation {
    private Activity activity;
    private Object monitor;
    private SensorManager sensors;
    private Sensor accel, gyro;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private boolean completionOnly;
    private static final long MS = 1000000L;
    private void report(String message) {
        android.util.Log.i("GuardME66",message);
        Bundle b=new Bundle();
        b.putString("stream",message+"\n");
        sendStatus(1,b);
    }
    private static Object field(Object o,String name) {
        try {
            Field f=o.getClass().getDeclaredField(name);
            f.setAccessible(true);
            return f.get(o);
        } catch(Exception e){throw new IllegalStateException(name,e);}
    }
    private void invoke(String method) {
        try {
            Method m=monitor.getClass().getDeclaredMethod(method);
            m.setAccessible(true);
            m.invoke(monitor);
        } catch(Exception e){throw new IllegalStateException(method,e);}
    }
    private boolean flag(String name){return (Boolean)field(monitor,name);}
    private Object ticket(){return field(monitor,"e");}
    private boolean ready(){
        return activity.hasWindowFocus() && !activity.isFinishing() && !activity.isDestroyed()
            && !activity.getSystemService(KeyguardManager.class).isKeyguardLocked()
            && activity.getSystemService(PowerManager.class).isInteractive() && flag("h");
    }
    private void check(boolean ok,String reason){if(!ok)throw new IllegalStateException(reason);}
    private void main(Runnable task){
        final Throwable[] error={null};
        runOnMainSync(()->{try{task.run();}catch(Throwable e){error[0]=e;}});
        if(error[0]!=null)throw new IllegalStateException(error[0]);
    }
    private void waitFor(Callable<Boolean> condition,long ms,String what) throws Exception {
        long until=elapsedRealtime()+ms;
        while(elapsedRealtime()<until){
            FutureTask<Boolean> f=new FutureTask<>(condition);
            ui.post(f);
            if(f.get(3,TimeUnit.SECONDS))return;
            sleep(40);
        }
        throw new IllegalStateException("Timeout "+what);
    }

    @Override public void onCreate(Bundle args){super.onCreate(args);completionOnly=args!=null && "yes".equals(args.getString("completionOnly"));start();}
    @Override public void onStart(){
        int result=Activity.RESULT_CANCELED;
        try{
            Intent open=new Intent().setClassName("com.example.guardme","com.example.guardme.MainActivity")
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            activity=startActivitySync(open);
            monitor=field(activity,"i");
            check(monitor.getClass().getName().equals("O.H"),"unexpected target");
            sensors=activity.getSystemService(SensorManager.class);
            accel=sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER);
            gyro=sensors.getDefaultSensor(Sensor.TYPE_GYROSCOPE);
            waitFor(()->ready() && !flag("i"),60000,"foreground test policy");
            if (!completionOnly) {
            report("READY negatives, waiting for explicit switch");
            armed();
            for(String name:new String[]{"walking","shake","spike","placement","bounce","incomplete","stale","overlap"})
                replay(name,false);
            }
            for(String name:completionOnly ? new String[]{"complete"} : new String[]{"cancel","complete"}){
                if (!completionOnly) {
                main(()->{invoke("d");invoke("e");});
                report("WAIT OFF then ON "+name);
                waitFor(()->ready() && !flag("i"),240000,"off");
                } else report("READY completion retry only");
                armed();
                replay(name,true);
                waitFor(()->field(ticket(),"a")==null && ready() && field(monitor,"g")!=null
                    && elapsedRealtimeNanos()-(Long)field(monitor,"m")<1000000000L,150000,"sheet closed, paired again");
                report("RECOVERED "+name);
            }
            report("WAIT final OFF");
            waitFor(()->!flag("i") && field(monitor,"g")==null,120000,"cleanup");
            result=Activity.RESULT_OK;
            report("DONE");
        } catch(Throwable e){
            report("STOP "+String.valueOf(e));
        } finally {
            try{if(monitor!=null)main(()->invoke("d"));}catch(Throwable ignored){}
            finish(result,new Bundle());
        }
    }
    private void armed() throws Exception {
        waitFor(()->ready() && flag("i") && !flag("j") && field(monitor,"g")!=null &&
            elapsedRealtimeNanos()-(Long)field(monitor,"m")<1000000000L,300000,"switch and live pair");
    }

    private static final class Frames {
        final List<float[]> rows=new ArrayList<>();
        int impact=-1;
        void add(double g,double spin,double x){rows.add(new float[]{(float)x,0,(float)(9.80665*g),(float)spin});}
        void rest(int n){for(int i=0;i<n;i++)add(1,0,0);}
        void low(int n,double g,double spin){for(int i=0;i<n;i++)add(g,spin,0);}
        void hit(double g){impact=rows.size();add(g,0,0);}
        Frames(String name){
            rest(25);
            switch(name){
                case "walking":
                    for(int i=0;i<140;i++)add(1+.15*Math.sin(i*.25),.4*Math.sin(i*.25+.4),0);
                    break;
                case "shake":
                    for(int j=0;j<2;j++){
                        if(j==1)rest(24);
                        for(int i=0;i<29;i++)add(1,0,i%7!=0?0:i%14==0?21:-21);
                    }
                    break;
                case "spike":hit(6);break;
                case "placement":low(8,.82,7);hit(3.2);break;
                case "incomplete":low(7,.3,7);break;
                case "overlap":low(7,.3,7);rest(3);low(3,.3,18);hit(3.2);break;
                case "bounce":low(7,.3,7);hit(3.2);rest(4);hit(2.8);break;
                case "cancel":case "stale":case "complete":
                    low(7,.3,7);hit(3.2);
                    if(name.equals("complete"))low(55,1.1,.55);
                    break;
                default:throw new IllegalArgumentException();
            }
            rest(130);
        }
    }

    // Borrow a public Android callback only as a carrier. Never retain its event.
    // Replace every axis and event timestamp, then restore before returning.
    private final class Feed implements SensorEventListener {
        final CountDownLatch done=new CountDownLatch(1);
        final Frames frames;
        final String name;
        SensorEventListener dest;
        Object session;
        int index, calls;
        long origin,candidate,registerNs,deliveryMax;
        final long[] cost=new long[800];
        String error;
        Feed(String n){name=n;frames=new Frames(n);}
        void begin(){
            check(ready() && flag("i") && !flag("j") && field(ticket(),"a")==null,"not eligible");
            invoke("d");
            long t=elapsedRealtimeNanos();
            invoke("e");
            registerNs=elapsedRealtimeNanos()-t;
            dest=(SensorEventListener)field(monitor,"g");
            check(dest!=null && dest.getClass().getName().equals("O.G"),"listener");
            sensors.unregisterListener(dest);
            session=field(dest,"c");
            check((Long)field(session,"i")==0L,"live samples in new session");
            check(sensors.registerListener(this,accel,20000,0),"carrier");
        }
        public void onAccuracyChanged(Sensor sensor,int accuracy){}
        public void onSensorChanged(SensorEvent e){
            if(done.getCount()==0)return;
            Sensor previous=e.sensor;
            long timestamp=e.timestamp;
            float x=e.values[0],y=e.values[1],z=e.values[2];
            try{
                check(ready() && flag("i") && !flag("j") && dest==field(monitor,"g"),"session ended");
                long now=elapsedRealtimeNanos();
                if(origin==0)origin=now;
                while(index<frames.rows.size() && origin+index*20L*MS<=now){
                    long mapped=origin+index*20L*MS;
                    deliveryMax=Math.max(deliveryMax,now-mapped);
                    float[] v=frames.rows.get(index);
                    boolean late=name.equals("stale") && index==frames.impact+1;
                    if(late && now-mapped<201*MS)return;
                    dispatch(e,gyro,mapped,0,v[3],0);
                    dispatch(e,accel,mapped,v[0],v[1],v[2]);
                    index++;
                    if((Long)field(session,"j")>0){
                        candidate=elapsedRealtimeNanos();
                        check(!(Boolean)field(session,"h") && field(ticket(),"a")!=null,"gate rejected");
                        done.countDown();
                        return;
                    }
                }
                if(index==frames.rows.size())done.countDown();
            }catch(Throwable t){error=t.toString();done.countDown();}
            finally{e.sensor=previous;e.timestamp=timestamp;e.values[0]=x;e.values[1]=y;e.values[2]=z;}
        }
        void dispatch(SensorEvent e,Sensor type,long time,float x,float y,float z){
            e.sensor=type;e.timestamp=time;e.values[0]=x;e.values[1]=y;e.values[2]=z;
            long before=elapsedRealtimeNanos();
            dest.onSensorChanged(e);
            cost[calls++]=elapsedRealtimeNanos()-before;
        }
    }

    private void replay(String name,boolean positive) throws Exception {
        Feed feed=new Feed(name);
        main(feed::begin);
        try{check(feed.done.await(12,TimeUnit.SECONDS),"carrier timeout");}
        finally{main(()->sensors.unregisterListener(feed));}
        check(feed.error==null,feed.error);
        long visible=0;
        if(positive){
            check(feed.candidate!=0,"missing candidate");
            waitFor(()->(Boolean)field(ticket(),"d"),3000,"visible");
            visible=elapsedRealtimeNanos();
        }
        long sum=0;
        for(long n:feed.cost)sum+=n;
        Arrays.sort(feed.cost,0,feed.calls);
        String stats=" calls="+feed.calls+" registerNs="+feed.registerNs+" meanNs="+sum/feed.calls+
            " medianNs="+feed.cost[feed.calls/2]+" maxNs="+feed.cost[feed.calls-1]+
            " maxLagNs="+feed.deliveryMax+" pairs="+field(feed.session,"i")+" breaks="+field(feed.session,"k")+
            " candidates="+field(feed.session,"j");
        if(positive)stats+=" decisionMs="+(feed.index-1-feed.frames.impact)*20+
            " presentationMs="+(visible-feed.candidate)/MS+" totalMs="+(visible-feed.origin)/MS;
        report(name+stats);
        check((Long)field(feed.session,"j")== (positive?1L:0L),"wrong candidate count");
        check(name.equals("stale") ? (Long)field(feed.session,"k")>0 : (Long)field(feed.session,"k")==0,"unexpected reset count");
    }
}
