pipeline {
    agent any

    options {
        disableConcurrentBuilds()
        timeout(time: 30, unit: 'MINUTES')
    }

    triggers {
        pollSCM('H/2 * * * *')
    }

    parameters {
        // The first choice is the default, also for builds that start by themselves.
        choice(name: 'DEPLOY_TARGET', choices: ['practice', 'azure'],
               description: 'practice: this computer. azure: the public virtual machine.')
    }

    stages {
        stage('Source Code Checkout') {
            steps {
                checkout scm
                script {
                    def sha = sh(script: 'git rev-parse --short=7 HEAD', returnStdout: true).trim()
                    env.TAG = "jenkins-${env.BUILD_NUMBER}-${sha}"
                }
            }
        }
        stage('Dependency Installation') {
            steps {
                sh 'python3 -m venv .venv'
                sh '.venv/bin/pip install -r requirements-dev.txt'
            }
        }
        stage('Build') {
            steps {
                sh '.venv/bin/python -m compileall -q app'
            }
        }
        stage('Testing') {
            steps {
                sh '.venv/bin/python -m pytest --junitxml=results.xml'
            }
            post {
                always { junit 'results.xml' }
            }
        }
        stage('Docker Build') {
            steps {
                sh 'docker build --platform linux/amd64 --build-arg APP_VERSION=$TAG -t results-portal:$TAG .'
            }
        }
        stage('Image Publishing') {
            steps {
                withCredentials([usernamePassword(credentialsId: 'dockerhub',
                        usernameVariable: 'DH_USER', passwordVariable: 'DH_TOKEN')]) {
                    sh '''
                        echo "$DH_TOKEN" | docker login -u "$DH_USER" --password-stdin
                        docker tag "results-portal:$TAG" "$DH_USER/results-portal:$TAG"
                        docker push "$DH_USER/results-portal:$TAG"
                        docker logout
                    '''
                }
            }
        }
        stage('Practice Deployment (not Azure)') {
            when { expression { params.DEPLOY_TARGET != 'azure' } }
            steps {
                sh 'bash scripts/deploy-practice.sh "results-portal:$TAG"'
            }
        }
        stage('Azure Deployment') {
            when { expression { params.DEPLOY_TARGET == 'azure' } }
            steps {
                withCredentials([
                        usernamePassword(credentialsId: 'azure-sp',
                            usernameVariable: 'AZ_ID', passwordVariable: 'AZ_SECRET'),
                        string(credentialsId: 'azure-tenant', variable: 'AZ_TENANT')]) {
                    sh '''
                        az login --service-principal -u "$AZ_ID" -p "$AZ_SECRET" \
                            --tenant "$AZ_TENANT" --output none
                        bash scripts/deploy.sh "hamzaasif684/results-portal:$TAG"
                    '''
                }
            }
        }
        stage('Verification') {
            steps {
                sh '''
                    if [ "${DEPLOY_TARGET:-practice}" = azure ]; then
                        curl -fsS --retry 5 --retry-all-errors "$(cat portal-url.txt)/" | grep "Results Portal"
                    else
                        docker exec portal-lb wget -qO- http://127.0.0.1/ | grep "Results Portal"
                    fi
                '''
            }
        }
    }

    post {
        always { sh 'az logout || true; docker logout || true' }
    }
}
