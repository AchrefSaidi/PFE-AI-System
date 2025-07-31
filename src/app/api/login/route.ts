import { NextResponse } from "next/server";
import {
  CognitoUserPool,
  CognitoUser,
  AuthenticationDetails,
} from "amazon-cognito-identity-js";

export async function POST(req: Request) {
  const { email, password } = await req.json();

  const UserPoolId = process.env.COGNITO_USER_POOL_ID as string;
  const ClientId = process.env.COGNITO_CLIENT_ID as string;

  if (!UserPoolId || !ClientId) {
    console.error("Missing Cognito configuration.");
    return NextResponse.json(
      { error: "Server misconfigured. Please contact support." },
      { status: 500 }
    );
  }

  const userPool = new CognitoUserPool({ UserPoolId, ClientId });

  const user = new CognitoUser({
    Username: email,
    Pool: userPool,
  });

  const authDetails = new AuthenticationDetails({
    Username: email,
    Password: password,
  });

  try {
    const session = await new Promise((resolve, reject) => {
      user.authenticateUser(authDetails, {
        onSuccess: resolve,
        onFailure: reject,
      });
    });

    const idToken = (session as any).getIdToken().getJwtToken();

    const res = NextResponse.json({ message: "Login successful" });
    res.cookies.set("token", idToken, {
      httpOnly: true,
      secure: process.env.NODE_ENV === "production",
      maxAge: 2 * 60 * 60,
      path: "/",
    });

    return res;
  } catch (err: any) {
    console.error("Login error:", err);
    return NextResponse.json({ error: "Invalid credentials" }, { status: 401 });
  }
}
