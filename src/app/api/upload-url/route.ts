import {
  S3Client,
  PutObjectCommand,
  ObjectCannedACL,
  CreateBucketCommand,
  HeadBucketCommand,
} from "@aws-sdk/client-s3";
import { getSignedUrl } from "@aws-sdk/s3-request-presigner";
import { NextResponse } from "next/server";

const s3 = new S3Client({
  endpoint: "http://localhost:9000",
  region: process.env.AWS_REGION!,
  forcePathStyle: true,
  credentials: {
    accessKeyId: process.env.AWS_ACCESS_KEY_ID!,
    secretAccessKey: process.env.AWS_SECRET_ACCESS_KEY!,
  },
});

const ensureBucketExists = async (bucketName: string) => {
  try {
    await s3.send(new HeadBucketCommand({ Bucket: bucketName }));
  } catch (error: any) {
    if (error.name === "NotFound") {
      console.log(`Bucket "${bucketName}" not found. Creating...`);
      await s3.send(new CreateBucketCommand({ Bucket: bucketName }));
      console.log(`Bucket "${bucketName}" created.`);
    } else {
      console.error("Error checking/creating bucket:", error);
      throw error;
    }
  }
};

export async function GET(req: Request) {
  try {
    const { searchParams } = new URL(req.url);
    const bucketName = process.env.AWS_S3_BUCKET!;

    const files = searchParams.getAll("files");

    if (!files.length) {
      return NextResponse.json({ error: "No files provided" }, { status: 400 });
    }

    await ensureBucketExists(bucketName);

    const signedUrls = await Promise.all(
      files.map(async (file) => {
        const [fileName, fileType] = file.split(":");
        if (!fileName || !fileType) {
          return null;
        }

        const key = `uploads/${Date.now()}-${fileName}`;
        const params = {
          Bucket: bucketName,
          Key: key,
          ContentType: fileType,
          ACL: ObjectCannedACL.private,
        };

        const command = new PutObjectCommand(params);
        const signedUrl = await getSignedUrl(s3, command, { expiresIn: 600 });

        return { fileName, signedUrl };
      })
    );

    return NextResponse.json({ signedUrls: signedUrls.filter(Boolean) });
  } catch (error) {
    console.error("Error generating signed URLs:", error);
    return NextResponse.json(
      { error: "Internal server error" },
      { status: 500 }
    );
  }
}
