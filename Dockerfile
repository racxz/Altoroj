# ---------- Build stage: compile AltoroJ and package the WAR ----------
FROM gradle:6.9.4-jdk8 AS build
WORKDIR /home/gradle/project
COPY --chown=gradle:gradle . .
# Gradle 6 still supports the legacy 'compile'/'archiveName' syntax used by this old build.gradle
RUN gradle war --no-daemon

# ---------- Runtime stage: Tomcat 7 (the version AltoroJ targets) ----------
FROM tomcat:7-jre8

# Remove the default Tomcat apps so AltoroJ is served at /
RUN rm -rf /usr/local/tomcat/webapps/*

# Deploy the WAR as ROOT so the app is reachable at http://localhost:<port>/
COPY --from=build /home/gradle/project/build/libs/altoromutual.war /usr/local/tomcat/webapps/ROOT.war

# Derby database directory (persists via the compose volume)
RUN mkdir -p /usr/local/tomcat/altoro-db
ENV CATALINA_OPTS="-Duser.home=/usr/local/tomcat/altoro-db"

EXPOSE 8080
CMD ["catalina.sh", "run"]
