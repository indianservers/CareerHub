"""Encrypted TOTP enrollment and replay-protected verification (RFC 6238)."""
import base64,hashlib,hmac,secrets,struct,time,uuid
from datetime import timedelta,timezone
from urllib.parse import quote
import jwt
from cryptography.fernet import Fernet
from fastapi import APIRouter,Depends,HTTPException,Request,Response
from pydantic import BaseModel,Field
from sqlalchemy import String,ForeignKey,JSON,select,update
from sqlalchemy.orm import Mapped,mapped_column
from .core import Base,db,settings
from .models import Scoped,User,Refresh,now
from .security import current,hasher,issue,guard_origin,permissions
from .operations.service import audit

class MFAFactor(Scoped,Base):
    __tablename__='user_mfa_factors'
    user_id:Mapped[str]=mapped_column(ForeignKey('users.id'),unique=True)
    secret:Mapped[str]=mapped_column(String(500))
    challenge_id:Mapped[str|None]=mapped_column(String(32))
    enabled:Mapped[bool]=mapped_column(default=False)
    last_step:Mapped[int]=mapped_column(default=-1)
    recovery_hashes:Mapped[list]=mapped_column(JSON,default=list)

router=APIRouter(prefix='/api/auth/mfa',tags=['Multi-factor authentication'])
class Proof(BaseModel):
    challenge:str=Field(max_length=3000)
    code:str=Field(min_length=6,max_length=100)
class PasswordProof(BaseModel):
    password:str=Field(max_length=256)

def cipher():
    key=settings().mfa_encryption_key
    if not key:raise HTTPException(503,'MFA encryption is not configured')
    return Fernet(key.get_secret_value().encode())

def totp(secret,step,digits=6):
    digest=hmac.new(base64.b32decode(secret),struct.pack('>Q',step),hashlib.sha1).digest()
    offset=digest[-1]&15
    return str((struct.unpack('>I',digest[offset:offset+4])[0]&0x7fffffff)%10**digits).zfill(digits)

def consume_code(factor,code):
    if code.isdigit() and len(code)==6:
        secret=cipher().decrypt(factor.secret.encode()).decode()
        step=int(time.time())//30
        for candidate in [step-1,step,step+1]:
            if candidate>factor.last_step and hmac.compare_digest(totp(secret,candidate),code):
                factor.last_step=candidate
                return True
    elif factor.enabled:
        digest=hashlib.sha256(code.encode()).hexdigest()
        if digest in factor.recovery_hashes:
            factor.recovery_hashes=[v for v in factor.recovery_hashes if not hmac.compare_digest(v,digest)]
            return True
    return False

async def challenge(session,user,remember=True):
    factor=await session.scalar(select(MFAFactor).where(MFAFactor.user_id==user.id).with_for_update())
    enrollment=None
    if not factor or not factor.enabled:
        enrollment=base64.b32encode(secrets.token_bytes(20)).decode()
        encrypted=cipher().encrypt(enrollment.encode()).decode()
        if factor:factor.secret=encrypted
        else:
            factor=MFAFactor(institution_id=user.institution_id,user_id=user.id,secret=encrypted)
            session.add(factor)
    issued=now()
    factor.challenge_id=secrets.token_hex(16)
    token=jwt.encode({'sub':user.id,'purpose':'mfa','remember':remember,'iat':issued,'exp':issued+timedelta(minutes=5),'aud':'placement-mfa','jti':factor.challenge_id,'enrollment':bool(enrollment)},settings().jwt_secret,algorithm='HS256')
    await session.commit()
    return {'mfa_required':True,'challenge':token,'enrollment_secret':enrollment,'enrollment_uri':f'otpauth://totp/CampusHub:{quote(user.email)}?secret={enrollment}&issuer=CampusHub' if enrollment else None}

@router.get('/status')
async def status(user=Depends(current),session=Depends(db)):
    factor=await session.scalar(select(MFAFactor).where(MFAFactor.user_id==user.id))
    return {'enabled':bool(factor and factor.enabled),'required_for_staff':settings().require_staff_mfa,'configured':bool(settings().mfa_encryption_key),'recovery_codes_remaining':len(factor.recovery_hashes) if factor and factor.enabled else 0,'can_disable':not (settings().require_staff_mfa and bool((await permissions(session,user))-{'self.read','self.write'}))}

@router.post('/enroll')
async def enroll(data:PasswordProof,request:Request,user=Depends(current),session=Depends(db)):
    from .auth_limits import enforce
    await enforce(session,request,'mfa-enroll',5)
    try:hasher.verify(user.password_hash,data.password)
    except Exception:raise HTTPException(401,'Invalid password')
    factor=await session.scalar(select(MFAFactor).where(MFAFactor.user_id==user.id))
    if factor and factor.enabled:raise HTTPException(409,'MFA is already enabled')
    return await challenge(session,user)

@router.post('/verify')
async def verify(data:Proof,request:Request,response:Response,session=Depends(db)):
    guard_origin(request)
    from .auth_limits import enforce
    await enforce(session,request,'mfa',10)
    try:claims=jwt.decode(data.challenge,settings().jwt_secret,algorithms=['HS256'],audience='placement-mfa',options={'require':['sub','exp','iat','jti']})
    except jwt.PyJWTError:raise HTTPException(401,'MFA challenge expired; sign in again')
    if claims.get('purpose')!='mfa':raise HTTPException(401,'Invalid challenge')
    user=await session.scalar(select(User).where(User.id==claims['sub']).with_for_update())
    if not user or not user.active or user.locked_until and user.locked_until.replace(tzinfo=timezone.utc)>now():raise HTTPException(401,'Account unavailable')
    factor=await session.scalar(select(MFAFactor).where(MFAFactor.user_id==user.id).with_for_update())
    if not factor or factor.challenge_id!=claims['jti']:raise HTTPException(401,'MFA challenge is unavailable or already used')
    if claims.get('enrollment') and factor.enabled:raise HTTPException(401,'Enrollment challenge was already used')
    valid=consume_code(factor,data.code)
    if not valid:
        user.failures+=1
        if user.failures>=5:user.locked_until=now()+timedelta(minutes=15)
        await session.commit()
        raise HTTPException(401,'Invalid or already used authentication code')
    codes=None
    if not factor.enabled:
        codes=[secrets.token_hex(8) for _ in range(10)]
        factor.recovery_hashes=[hashlib.sha256(v.encode()).hexdigest() for v in codes]
        factor.enabled=True
        await session.execute(update(Refresh).where(Refresh.user_id==user.id).values(revoked=True))
    factor.challenge_id=None
    user.failures=0;user.locked_until=None
    audit(session,request,user,'auth.mfa_verified',user)
    result=await issue(session,user,response,remember=claims.get('remember',True),mfa_verified=True)
    if codes:result['recovery_codes']=codes
    return result


class ManagementProof(PasswordProof):
    code:str=Field(min_length=6,max_length=100)

async def management_proof(data,request,user,session):
    guard_origin(request)
    from .auth_limits import enforce
    await enforce(session,request,'mfa-manage',5)
    user=await session.scalar(select(User).where(User.id==user.id).with_for_update().execution_options(populate_existing=True))
    factor=await session.scalar(select(MFAFactor).where(MFAFactor.user_id==user.id).with_for_update())
    if not factor or not factor.enabled:raise HTTPException(409,'Set up an authenticator first')
    valid=False
    if user.active and not (user.locked_until and user.locked_until.replace(tzinfo=timezone.utc)>now()):
        try:valid=hasher.verify(user.password_hash,data.password)
        except Exception:pass
    if not valid or not consume_code(factor,data.code):
        user.failures+=1
        if user.failures>=5:user.locked_until=now()+timedelta(minutes=15)
        await session.commit();raise HTTPException(401,'Invalid password or authentication code')
    factor.challenge_id=None;user.failures=0;user.locked_until=None
    return user,factor

@router.post('/recovery-codes')
async def renew_codes(data:ManagementProof,request:Request,user=Depends(current),session=Depends(db)):
    user,factor=await management_proof(data,request,user,session)
    codes=[secrets.token_hex(8) for _ in range(10)]
    factor.recovery_hashes=[hashlib.sha256(v.encode()).hexdigest() for v in codes]
    audit(session,request,user,'auth.mfa_recovery_codes_renewed',user)
    await session.commit();return {'recovery_codes':codes}

@router.post('/disable')
async def disable(data:ManagementProof,request:Request,user=Depends(current),session=Depends(db)):
    if settings().require_staff_mfa and bool((await permissions(session,user))-{'self.read','self.write'}):raise HTTPException(403,'Institution policy requires MFA for staff')
    user,factor=await management_proof(data,request,user,session)
    await session.delete(factor)
    await session.execute(update(Refresh).where(Refresh.user_id==user.id).values(revoked=True))
    audit(session,request,user,'auth.mfa_disabled',user)
    await session.commit();return {'enabled':False,'sign_in_required':True}
